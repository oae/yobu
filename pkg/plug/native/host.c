// yobu-plug: one plugin file, one text, one answer. Here is what lies below Blood: the memory, the stack and the wall.
// All the memory it will ever have is taken before the wall. Behind the wall it can do three things: read descriptor 0,
// write descriptor 1, end. Every limit ends the process, so a plugin never sees one.
#define _GNU_SOURCE
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <sys/auxv.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>

#define KB 1024ul
#define MB (1024 * KB)
#define HOLE (64 * MB)         // nothing below the stack: more than any single frame of the engine
#define STACK (4 * MB)
#define EDGE (64 * KB)         // the largest page of any system this runs on
#define ARENA (140 * MB)       // 32 MB, 100 times the largest text, and room for the pieces in between
#define REFUSED 9              // the exit code when there is no wall

int plug_work(void);           // work.blood: 1 when it is done

static _Noreturn void end(int code) {
    syscall(SYS_exit_group, code);
    __builtin_trap();
}

// ---------------------------------------------------------------- the pipe

// One frame: the length of what follows, its kind, its bytes. Nothing comes after it.
_Noreturn void plug_answer(char kind, const char *b, size_t n) {
    char head[5];
    uint32_t len = (uint32_t)n + 1;
    memcpy(head, &len, 4);
    head[4] = kind;
    if (write(1, head, 5) != 5) end(1);
    while (n) {
        ssize_t k = write(1, b, n);
        if (k <= 0) end(1);
        b += k; n -= (size_t)k;
    }
    end(0);
}
static _Noreturn void fail(void) { plug_answer('F', NULL, 0); }
static void fault(int s) { (void)s; fail(); }              // the stack is full, or something is broken

void plug_hear(char *b, size_t n) {
    while (n) {
        ssize_t k = read(0, b, n);
        if (k <= 0) end(1);
        b += k; n -= (size_t)k;
    }
}

// ---------------------------------------------------------------- memory: one piece
// Blocks lie side by side. A free one is joined with its free neighbours and kept in the list of its size class.

typedef struct Blk { uint32_t size, prev, free, unused; struct Blk *next, *back; } Blk;   // the last two only in a free block
#define HEAD 16u
static char *arena;
static Blk *bins[256];
static uint32_t steps_of[32], sizes, used, most;

static Blk *after(Blk *b) { return (Blk *)((char *)b + HEAD + b->size); }
static int bin_of(uint32_t n, int *hi, int *lo) {
    if (n < 128) { *hi = 6; *lo = (int)(n >> 4); }                               // 16 bytes apart
    else { *hi = 31 - __builtin_clz(n); *lo = (int)((n >> (*hi - 3)) & 7); }     // 8 steps for every doubling
    return *hi * 8 + *lo;
}
static void bin_put(Blk *b) {
    int h, l, i = bin_of(b->size, &h, &l);
    b->free = 1; b->back = NULL; b->next = bins[i];
    if (b->next) b->next->back = b;
    bins[i] = b; steps_of[h] |= 1u << l; sizes |= 1u << h;
}
static void bin_take(Blk *b) {
    int h, l, i = bin_of(b->size, &h, &l);
    if (b->next) b->next->back = b->back;
    if (b->back) b->back->next = b->next;
    else if (!(bins[i] = b->next) && !(steps_of[h] &= ~(1u << l))) sizes &= ~(1u << h);
    b->free = 0;
}
static void swallow(Blk *b, Blk *next) {                    // the free block behind b becomes part of it
    bin_take(next);
    b->size += HEAD + next->size;
    after(b)->prev = b->size;
}
static void cut(Blk *b, uint32_t n) {                       // keeps n bytes, gives the rest back
    if (b->size < n + HEAD + 32) return;
    Blk *r = (Blk *)((char *)b + HEAD + n);
    r->size = b->size - n - HEAD; r->prev = n; r->free = 0; b->size = n;
    after(r)->prev = r->size;
    if (after(r)->free) swallow(r, after(r));
    bin_put(r);
}
static void count(Blk *b) { used += b->size + HEAD; if (used > most) fail(); }
static uint32_t fit(size_t n) { if (n > ARENA) fail(); return n < 32 ? 32 : ((uint32_t)n + 15) & ~15u; }

// The system's own library asks for a little before `main`.
static char early[16 * KB] __attribute__((aligned(16)));
static size_t early_used;

static void *take(size_t size) {
    uint32_t n = fit(size), want = n < 128 ? n : n + (1u << (28 - __builtin_clz(n))) - 1;   // every block of this class is large enough
    if (!arena) {
        char *p = early + early_used;
        if (n > sizeof early - early_used) end(REFUSED);
        early_used += n;
        return p;
    }
    int h, l;
    bin_of(want, &h, &l);
    uint32_t m = steps_of[h] >> l << l;
    if (!m) {
        uint32_t t = h < 31 ? sizes >> (h + 1) << (h + 1) : 0;
        if (!t) fail();
        h = __builtin_ctz(t); m = steps_of[h];
    }
    Blk *b = bins[h * 8 + __builtin_ctz(m)];
    bin_take(b); cut(b, n); count(b);
    return (char *)b + HEAD;
}
void *malloc(size_t size) { return take(size); }
static int is_early(const char *p) { return p >= early && p < early + sizeof early; }
void free(void *p) {
    if (!p || is_early(p)) return;
    Blk *b = (Blk *)((char *)p - HEAD);
    if (b->free) fail();
    used -= b->size + HEAD;
    if (after(b)->free) swallow(b, after(b));
    if (b->prev != UINT32_MAX) {
        Blk *w = (Blk *)((char *)b - b->prev - HEAD);
        if (w->free) { bin_take(w); w->size += HEAD + b->size; after(w)->prev = w->size; b = w; }
    }
    bin_put(b);
}
void *calloc(size_t c, size_t s) {
    size_t n;
    if (__builtin_mul_overflow(c, s, &n)) fail();
    return memset(take(n), 0, n);
}
size_t malloc_usable_size(void *p) { return p ? ((Blk *)((char *)p - HEAD))->size : 0; }
void *realloc(void *p, size_t size) {
    if (!p) return take(size);
    if (is_early(p)) end(REFUSED);
    Blk *b = (Blk *)((char *)p - HEAD);
    uint32_t n = fit(size), had = b->size;
    if (n > had && after(b)->free && had + HEAD + after(b)->size >= n) swallow(b, after(b));   // grows in place
    if (n <= b->size) { used -= had + HEAD; cut(b, n); count(b); return p; }
    void *q = take(size);
    memcpy(q, p, had);
    free(p);
    return q;
}
int posix_memalign(void **to, size_t edge, size_t n) { if (edge > 16) fail(); *to = take(n); return 0; }

// From here on it may hold this much.
void plug_room(size_t n) { most = n < ARENA ? (uint32_t)n : (uint32_t)ARENA; }

static int take_memory(void) {
    char *all = mmap(NULL, HOLE + STACK + EDGE + ARENA + EDGE, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (all == MAP_FAILED) return -1;
    char *a = all + HOLE + STACK + EDGE;
    if (mprotect(all + HOLE, STACK, PROT_READ | PROT_WRITE) || mprotect(a, ARENA, PROT_READ | PROT_WRITE)) return -1;
    madvise(a, ARENA, MADV_NOHUGEPAGE);                     // or a small text costs 2 MB
    Blk *b = (Blk *)a, *e = (Blk *)(a + ARENA - HEAD);
    b->size = ARENA - 2 * HEAD; b->prev = UINT32_MAX;
    e->size = 0; e->prev = b->size; e->free = 0;
    bin_put(b);
    arena = a; most = ARENA;
    return 0;
}

// ---------------------------------------------------------------- the wall

// A second wall where the kernel has it. The numbers are the kernel's own; the headers of an older system lack some.
static int landlock(void) {
    long abi = syscall(SYS_landlock_create_ruleset, NULL, 0, 1);
    if (abi < 1) return 0;
    const struct { uint64_t files, net, scoped; } all = {
        .files = abi >= 5 ? 0xffff : abi >= 3 ? 0x7fff : abi >= 2 ? 0x3fff : 0x1fff,
        .net = abi >= 4 ? 3 : 0, .scoped = abi >= 6 ? 3 : 0,
    };
    long fd = syscall(SYS_landlock_create_ruleset, &all, sizeof all, 0);
    if (fd < 0) return -1;
    long r = syscall(SYS_landlock_restrict_self, fd, 0);
    close((int)fd);
    return (int)r;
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

static int three_calls(void) {
    static const struct sock_filter f[] = {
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
    const struct sock_fprog p = { sizeof f / sizeof f[0], (struct sock_filter *)f };
    return (int)syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &p);
}

// ---------------------------------------------------------------- the way in

// A static program asks the system for its own path when it starts and keeps it: the login name and the home folder.
// These stand in the place of the library's own, so the path is never asked for. The second one is only there because
// it shares an object file with the first in newer libraries.
const char *_dl_get_origin(void) { return (char *)-1; }
char *_dl_canonicalize(int fd) { (void)fd; return NULL; }
// Blood looks for sanitizers with it. There are none in a static program.
void *dlsym(void *in, const char *name) { (void)in; (void)name; return NULL; }

static _Noreturn void on_own_stack(void) {
    // The old stack holds the path of this program, its arguments and environment and the user's number. The path is
    // the last thing on it.
    const char *path = (const char *)getauxval(AT_EXECFN);
    uintptr_t page = getauxval(AT_PAGESZ), top = ((uintptr_t)path + strlen(path) + 9 + page - 1) & ~(page - 1);
    if (munmap((void *)(top - 8 * MB), 8 * MB) || landlock() || three_calls()) end(REFUSED);
    if (write(1, "W", 1) != 1) end(1);
    end(plug_work() == 1 ? 0 : 1);
}

int main(void) {
    if (prctl(PR_SET_DUMPABLE, 0) || syscall(SYS_close_range, 2u, ~0u, 0)) return REFUSED;
    const struct rlimit none = { 0, 0 }, second = { 1, 1 };
    if (setrlimit(RLIMIT_CORE, &none) || setrlimit(RLIMIT_CPU, &second) || prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) || take_memory())
        return REFUSED;
    static char spare[64 * KB] __attribute__((aligned(16)));
    const stack_t s = { .ss_sp = spare, .ss_size = sizeof spare };
    const struct sigaction act = { .sa_handler = fault, .sa_flags = SA_ONSTACK };
    if (sigaltstack(&s, NULL) || sigaction(SIGSEGV, &act, NULL) || sigaction(SIGBUS, &act, NULL)) return REFUSED;
    char *stack = arena - EDGE;
#if defined(__x86_64__)
    __asm__ volatile("mov %0, %%rsp\n xor %%ebp, %%ebp\n call *%1" :: "r"(stack), "r"(on_own_stack) : "memory");
#elif defined(__aarch64__)
    __asm__ volatile("mov sp, %0\n mov x29, xzr\n blr %1" :: "r"(stack), "r"(on_own_stack) : "memory", "x30");
#endif
    __builtin_unreachable();
}
