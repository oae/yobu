// yobu-plug: one plugin, behind a wall. Here is what happens before the first instruction of it runs.
//   yobu-plug STARTER                 reads a plugin.json; that is a part of this program, not of a plugin
//   yobu-plug once DIGEST STARTER     one question on descriptor 0, one answer on 1, end; the image is descriptor 3
//   yobu-plug awake DIGEST STARTER    a question in the memory 4 and an answer in the memory 5 for every byte on 0, until 0 ends
// STARTER is the number of the process that starts it: it does not run without that one.
// The order is part of the wall: a copy of the image that nobody can change, the digest of that copy, the copy in its
// place, then every step of main() in the order it stands there, then the list of everything that is given back. The rest
// is done by last.c, which is all that stays of this program.
// All the memory a plugin will ever have is set aside here. Behind the wall it can do three things: read descriptor 0,
// write descriptor 1, end. Every limit ends the process, so a plugin never sees one.
#define _GNU_SOURCE
#include "last.h"
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/auxv.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/rseq.h>
#include <sys/sendfile.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <linux/audit.h>
#include <linux/seccomp.h>
#if defined(__x86_64__)
#include <sys/platform/x86.h>
#endif

#define KB 1024ul
#define MB (1024 * KB)
#define CLICK_ROOM (128 * MB)
#define AWAKE_ROOM (32 * MB)

// work.blood
int plug_allowed(const uint8_t *image, size_t n, const uint8_t *digest, size_t digest_n);
uint64_t plug_manifest(const uint8_t *json, size_t n, uint8_t *out, size_t room);

// Only the headers of a new system have these.
#ifndef AT_RSEQ_FEATURE_SIZE
#define AT_RSEQ_FEATURE_SIZE 27
#define AT_RSEQ_ALIGN 28
#endif
// And this one only a header that the C library's own does not allow beside it.
#define SS_AUTODISARM (1u << 31)

static _Noreturn void refuse(void) { _exit(NO_WALL); }

// Stands in the place of an image when there is none.
static void manifest(const struct begin *d, const uint8_t *in, size_t name, size_t n) {
    static uint8_t out[8 * KB];
    size_t k = plug_manifest(in + name, n, out, sizeof out);
    d->say(d, k > 1 ? 'T' : k ? 'N' : 'F', out, k > 1 ? k : 0);       // N: it is for a newer Yobu
}

// ---------------------------------------------------------------- the image

// As `yobu plugin build` writes it. The first page holds this and `places` numbers: where in the data an address
// stands, as if the image began at 0. Behind it comes what is laid into the memory: `travels` bytes, zeros after them.
struct image {
    char magic[4];
    uint32_t cpu, entry, code, data, travels, memory, places;
    uint32_t place[];
};
#define PAGE 16384u                  // of an image; no processor's page may be larger here
#define IMAGE_MOST (4 * MB)
#if defined(__x86_64__)
#define CPU 62
#elif defined(__aarch64__)
#define CPU 183
#endif

// Whether this processor has everything that the kit builds images for: x86-64-v3, ARMv8.2 (CPUS in kit.blood).
static int fits(void) {
#if defined(__x86_64__)
#define HAS CPU_FEATURE_ACTIVE
    return HAS(CMPXCHG16B) && HAS(LAHF64_SAHF64) && HAS(POPCNT) && HAS(SSE3) && HAS(SSSE3) && HAS(SSE4_1) && HAS(SSE4_2)
        && HAS(AVX) && HAS(AVX2) && HAS(BMI1) && HAS(BMI2) && HAS(F16C) && HAS(FMA) && HAS(LZCNT) && HAS(MOVBE);
#elif defined(__aarch64__)
    const unsigned long need = HWCAP_ATOMICS | HWCAP_CRC32 | HWCAP_ASIMDRDM | HWCAP_DCPOP;
    return (getauxval(AT_HWCAP) & need) == need;
#endif
}

struct file { int fd; size_t n; const uint8_t *at; };

// What is looked at from here on is a copy that nobody can change, whatever happens to the file.
static struct file sealed(int from) {
    struct stat s;
    if (fstat(from, &s) || !S_ISREG(s.st_mode) || s.st_size < PAGE || s.st_size > (off_t)IMAGE_MOST) _exit(CHANGED);
    int fd = memfd_create("plugin", MFD_CLOEXEC | MFD_ALLOW_SEALING | 0x10 /* MFD_EXEC */);
    if (fd < 0 && errno == EINVAL) fd = memfd_create("plugin", MFD_CLOEXEC | MFD_ALLOW_SEALING);     // before Linux 6.3
    if (fd < 0) refuse();
    size_t n = (size_t)s.st_size;
    for (size_t left = n; left;) {
        ssize_t k = sendfile(fd, from, NULL, left);
        if (k <= 0) _exit(CHANGED);
        left -= (size_t)k;
    }
    if (fcntl(fd, F_ADD_SEALS, F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL)) refuse();
    void *at = mmap(NULL, n, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0);
    if (at == MAP_FAILED) refuse();
    return (struct file){ fd, n, at };
}

static const struct image *checked(struct file f) {
    const struct image *h = (const void *)f.at;
    if (memcmp(h->magic, "YPI2", 4) || h->cpu != CPU || h->memory > 4 * IMAGE_MOST || h->travels > h->memory || h->data > h->travels
        || h->code > h->data || h->entry < h->code || h->entry >= h->data || (h->code | h->data | h->memory) % PAGE
        || h->places > (PAGE - sizeof *h) / 4 || f.n != PAGE + (size_t)h->travels) refuse();
    for (uint32_t i = 0; i < h->places; i++) if (h->place[i] < h->data || h->place[i] > h->memory - 8) refuse();
    return h;
}

// Three kinds of memory: what comes before its code can only be read, its code can never be written, its data never be run.
static door *lay(struct file f, const struct image *h, uint8_t *to) {
    if (h->code && mmap(to, h->code, PROT_READ, MAP_PRIVATE | MAP_FIXED, f.fd, PAGE) != to) refuse();
    uint8_t *code = to + h->code;
    if (mmap(code, h->data - h->code, PROT_READ | PROT_EXEC, MAP_PRIVATE | MAP_FIXED, f.fd, (off_t)PAGE + h->code) != code) refuse();
    memcpy(to + h->data, f.at + PAGE + h->data, h->travels - h->data);
    for (uint32_t i = 0; i < h->places; i++) {
        uint64_t v;
        memcpy(&v, to + h->place[i], 8);
        v += (uintptr_t)to;
        memcpy(to + h->place[i], &v, 8);
    }
    return (door *)(void *)(to + h->entry);
}

// ---------------------------------------------------------------- the wall

// A second wall where the kernel has it, with every right that this kernel knows. The numbers are its own; the headers of
// an older system lack some. scripts/e2e/plug.py says when one of a newer kernel is missing here.
struct rights { uint64_t files, net, scoped, quiet[3], used; };
static void landlock(void) {
    static const struct { int since; struct rights more; } table[] = {
        { 1, { .files = 0x1fff } }, { 2, { .files = 1 << 13 } }, { 3, { .files = 1 << 14 } }, { 4, { .net = 3 } }, { 5, { .files = 1 << 15 } },
        { 6, { .scoped = 3 } }, { 9, { .files = 1 << 16 } }, { 10, { .net = 3 << 2 } }, { 12, { .used = 3 } },
    };
    const long abi = syscall(SYS_landlock_create_ruleset, NULL, 0, 1);
    if (abi < 1) return;
    struct rights all = { 0 };
    for (size_t i = 0; i < sizeof table / sizeof *table && table[i].since <= abi; i++) {
        all.files |= table[i].more.files;
        all.net |= table[i].more.net;
        all.scoped |= table[i].more.scoped;
        all.used |= table[i].more.used;
    }
    long fd = syscall(SYS_landlock_create_ruleset, &all, sizeof all, 0);
    if (fd < 0 || syscall(SYS_landlock_restrict_self, fd, 0)) refuse();
    close((int)fd);
}

#if defined(__x86_64__)
#define MACHINE AUDIT_ARCH_X86_64
#elif defined(__aarch64__)
#define MACHINE AUDIT_ARCH_AARCH64
#endif
#define LOAD(field) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, field))
#define IF(v, yes, no) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (v), (yes), (no))
#define PASS BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
#define KILL BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS)

static const struct sock_filter three_calls[] = {
    LOAD(arch), IF(MACHINE, 1, 0), KILL,      //  0.. 2  calls in the way of a 32-bit program have other numbers
    LOAD(nr),                                 //  3      an x32 number is simply not one of the three
    IF(SYS_exit_group, 9, 0),                 //  4      -> 14
    IF(SYS_read, 1, 0),                       //  5      -> 7
    IF(SYS_write, 2, 8),                      //  6      -> 9 or 15
    LOAD(args[0]), IF(0, 2, 6),               //  7.. 8  read: only descriptor 0 -> 11
    LOAD(args[0]), IF(1, 0, 4),               //  9..10  write: only descriptor 1 -> 11
    BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0]) + 4),    // 11  and its high half is 0
    IF(0, 1, 2), KILL,                        // 12..13  -> 14
    PASS, KILL,                               // 14..15
};

// ---------------------------------------------------------------- what is given back

// The first stack holds the path of this program, its environment and the user's number. The path is the last thing on it.
static uintptr_t first_stack(void) {
    const char *path = (const char *)getauxval(AT_EXECFN);
    const uintptr_t page = getauxval(AT_PAGESZ);
    return ((uintptr_t)path + strlen(path) + 9 + page - 1) & ~(page - 1);
}

// From the first address to the last one, but for `keep`: this program, its library and data, that stack, and the pages
// where the kernel shows the time. Whether something is there does not matter to the kernel.
static void give_back(struct plan *p, struct piece *keep, int keeps) {
    uintptr_t at = 0;
    for (int i = 0; i < keeps; i++) {
        for (int j = i + 1; j < keeps; j++) if (keep[j].at < keep[i].at) { struct piece k = keep[i]; keep[i] = keep[j]; keep[j] = k; }
        if (keep[i].at > at) p->gone[p->pieces++] = (struct piece){ at, keep[i].at - at };
        at = keep[i].at + keep[i].n;
    }
    p->gone[p->pieces++] = (struct piece){ at, 0 };
}

// ---------------------------------------------------------------- what the kernel knows of this process

// Every signal does what it does in a new program, whatever the starter had, and none is held back. Then the five of a
// crash get a handler that ends the process: on its own way the kernel writes bytes of the code into the system's log.
// The handler has a stack of its own, from its beginning each time, or an image could leave it none.
static void signals(uint8_t *stack) {
    const unsigned long none[4] = { 0 };
    for (int s = 1; s <= 64; s++) if (s != SIGKILL && s != SIGSTOP && syscall(SYS_rt_sigaction, s, none, NULL, 8)) refuse();
    const stack_t own = { .ss_sp = stack, .ss_size = ((size_t)sysconf(_SC_MINSIGSTKSZ) + 4 * KB + 15) & ~15ul, .ss_flags = (int)SS_AUTODISARM };
    if (syscall(SYS_rt_sigprocmask, SIG_SETMASK, none, NULL, 8) || sigaltstack(&own, NULL)) refuse();
    const struct sigaction end = { .sa_handler = died, .sa_flags = SA_ONSTACK };
    const int crash[] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP };
    for (int i = 0; i < 5; i++) if (sigaction(crash[i], &end, NULL)) refuse();
}

// The C library has given the kernel three places to write to, which will be gone: two for the end of a thread, and one
// where it notes for every thread on which core it runs. For the last one it wants to hear the size again that the library
// told it, which is not the size that this one shows.
static void no_notes(void) {
    if (syscall(SYS_set_robust_list, NULL, 3 * sizeof(void *)) || syscall(SYS_set_tid_address, NULL) < 0) refuse();
    if (!__rseq_size) return;
    void *at = (char *)__builtin_thread_pointer() + __rseq_offset;
    const unsigned long edge = getauxval(AT_RSEQ_ALIGN), all = getauxval(AT_RSEQ_FEATURE_SIZE);
    const unsigned long sizes[] = { 32, __rseq_size, edge ? (all + edge - 1) / edge * edge : 32 };
    for (int i = 0; i < 3; i++) if (!syscall(SYS_rseq, at, sizes[i], RSEQ_FLAG_UNREGISTER, RSEQ_SIG)) return;
    refuse();
}

// ---------------------------------------------------------------- the way in

// A static program asks the system for its own path when it starts and keeps it: the login name and the home folder.
// These stand in the place of the library's own, so the path is never asked for. The second one is only there because
// it shares an object file with the first in newer libraries.
const char *_dl_get_origin(void) { return (char *)-1; }
char *_dl_canonicalize(int fd) { (void)fd; return NULL; }
// Blood looks for sanitizers with it. There are none in a static program.
void *dlsym(void *in, const char *name) { (void)in; (void)name; return NULL; }

static void *shared(int fd, size_t n, int how) {
    void *at = mmap(NULL, n, how, MAP_SHARED, fd, 0);
    if (at == MAP_FAILED) refuse();
    return at;
}

int main(int argc, char **argv) {
    const int image = argc == 4, awake = image && !strcmp(argv[1], "awake");
    if (!image && argc != 2) refuse();
    const struct rlimit none = { 0, 0 }, seconds = { awake ? 2 : 1, awake ? 2 : 1 };
    if (prctl(PR_SET_DUMPABLE, 0) || prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) || setrlimit(RLIMIT_CORE, &none) || setrlimit(RLIMIT_CPU, &seconds)) refuse();
    struct stat s;
    for (int fd = 0; fd < 2; fd++) if (fstat(fd, &s) || !S_ISFIFO(s.st_mode)) refuse();       // it may read from one and write to the other

    struct file f = { 0 };
    const struct image *h = NULL;
    if (image) {
        if (!fits()) _exit(WRONG_CPU);
        f = sealed(3);
        if (!plug_allowed(f.at, f.n, (const uint8_t *)argv[2], strlen(argv[2]))) _exit(CHANGED);
        h = checked(f);
    }

    const size_t body = h ? h->memory : 0, room = awake ? AWAKE_ROOM : CLICK_ROOM, all = HOLE + STACK + body + room;
    uint8_t *hole = mmap(NULL, all, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (hole == MAP_FAILED || mprotect(hole + HOLE, all - HOLE, PROT_READ | PROT_WRITE)) refuse();
    // Memory comes in small pages, or a small text costs 2 MB. What only a large text gets to may come in large ones, also
    // for a child of the daemon, whose unit says no to them: a small one costs a microsecond, and there are thousands.
    prctl(PR_SET_THP_DISABLE, 0, 0, 0, 0);
    madvise(hole + HOLE, awake ? all - HOLE : STACK + body + 4 * MB, MADV_NOHUGEPAGE);
    uint8_t *top = hole + HOLE + STACK;

    struct plan *p = (struct plan *)(top - ((sizeof *p + 63) & ~63ul));
    p->image = h ? lay(f, h, top) : NULL;
    p->door = h ? enter : manifest;
    p->begin.room = top + body;
    p->begin.size = room;
    if (awake) {
        p->question = shared(4, QUESTION_ROOM, PROT_READ);
        p->answer = shared(5, ANSWER_ROOM, PROT_READ | PROT_WRITE);
    }
    memcpy(p->rules, three_calls, sizeof three_calls);
    p->wall = (struct sock_fprog){ sizeof three_calls / sizeof *three_calls, p->rules };
    if (image) {
        const uintptr_t page = getauxval(AT_PAGESZ), from = (uintptr_t)__start_lastpage & ~(page - 1);
        struct piece keep[] = {
            { (uintptr_t)hole, all }, { from, (((uintptr_t)__stop_lastpage + page - 1) & ~(page - 1)) - from },
            { (uintptr_t)p->question, QUESTION_ROOM }, { (uintptr_t)p->answer, ANSWER_ROOM },
        };
        give_back(p, keep, awake ? 4 : 2);
    } else p->gone[p->pieces++] = (struct piece){ first_stack() - 8 * MB, 8 * MB };

#if QUIET
    // A core of its own for as long as it runs, and a processor that guesses nothing for it, neither where a branch goes nor
    // whether a load may overtake a store. Not every kernel and processor has them. docs/BUILD-CONTRACT.md: what they cost.
    prctl(PR_SCHED_CORE, PR_SCHED_CORE_CREATE, 0, PR_SCHED_CORE_SCOPE_THREAD, 0);
    prctl(PR_SET_SPECULATION_CTRL, PR_SPEC_INDIRECT_BRANCH, PR_SPEC_FORCE_DISABLE, 0, 0);
    prctl(PR_SET_SPECULATION_CTRL, PR_SPEC_STORE_BYPASS, PR_SPEC_FORCE_DISABLE, 0, 0);
#endif
    if (syscall(SYS_close_range, 2u, ~0u, 0)) refuse();
    signals(hole + HOLE);
    no_notes();
    // First the wish to end with the starter, then the look: so it does not matter when that one goes.
    if (prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != atoi(argv[argc - 1])) refuse();
    if (unshare(CLONE_VM)) refuse();                       // does nothing, and that only for a single thread
    landlock();
#if defined(__x86_64__)
    if (prctl(PR_SET_TSC, PR_TSC_SIGSEGV)) refuse();       // and with it goes the clock
    __asm__ volatile("mov %0, %%rsp\n xor %%ebp, %%ebp\n call *%1" :: "r"(p), "r"(last), "D"(p) : "memory");
#elif defined(__aarch64__)
    prctl(PR_SET_TSC, PR_TSC_SIGSEGV);                     // before Linux 6.12 nobody can take it away there
    register struct plan *x0 __asm__("x0") = p;
    __asm__ volatile("mov sp, %0\n mov x29, xzr\n blr %1" :: "r"(p), "r"(last), "r"(x0) : "memory", "x30");
#endif
    __builtin_unreachable();
}
