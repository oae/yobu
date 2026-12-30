// yobu-plug on a Mac: one plugin, behind a wall. Here is what happens before the first instruction of it runs. It is started as host.c
// is on Linux and says the same, so the daemon does not see a difference:
//   yobu-plug STARTER                 reads a plugin.json; that is a part of this program, not of a plugin
//   yobu-plug once DIGEST STARTER     one question on descriptor 0, one answer on 1, end; the image is descriptor 3
//
// The wall is macOS' sandbox, which can also say which calls of the system a process may make. Four are left: read, write, end, and give
// memory back. No other one is answered, neither of the Unix half of the kernel nor of Mach, so there is no file, no network, no program,
// no other process, no more memory. Every descriptor but 0 and 1 is closed, and what this program had in its memory is given back: its
// path, and with it perhaps the name of the person. What stays is one page of it, and the libraries of the system that all programs
// share, which know nothing of this one.
#include "../../daemon/native/rules.h"
#include <errno.h>
#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <sandbox.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/ptrace.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <mach-o/dyld.h>

#define KB 1024ul
#define MB (1024 * KB)
#define HOLE (64 * MB)               // nothing below the stack: more than any single frame of a plugin
#define STACK (4 * MB)               // at its lower end is that of the handler
#define ROOM (128 * MB)
#define ANSWER_MOST 4000000u

// The exit codes that are not the image's own, as in last.h. With 16 times a number, NO_WALL says where it went wrong.
#define NO_WALL 9
#define CHANGED 8
#define WRONG_CPU 7
#define SILENT 1

// work.blood
int plug_allowed(const uint8_t *image, size_t n, const uint8_t *digest, size_t digest_n);
uint64_t plug_manifest(const uint8_t *json, size_t n, uint8_t *out, size_t room);

// Door 1, as last.h has it for Linux.
struct begin {
    uint8_t *room;
    size_t size;
    void (*say)(const struct begin *, uint32_t kind, const uint8_t *, size_t);
    void (*quit)(int);
};
typedef void door(const struct begin *, const uint8_t *in, size_t name, size_t n);
struct piece { uintptr_t at; size_t n; };
struct plan {
    struct begin begin;              // first, so that `say` finds the rest
    door *image;                     // its first instruction, NULL for a plugin.json; `enter` takes it from here
    door *door;
    uint32_t pieces;
    struct piece gone[1024];
};
_Static_assert(offsetof(struct plan, image) == 32, "enter: takes it from there");

// ---------------------------------------------------------------- the last page

// A section of its own, which begins with a page. Nothing here may need anything that lies outside of it.
#define HERE __attribute__((section("__TEXT,__last,regular,pure_instructions"), noinline))
extern const char last_begins[] __asm("section$start$__TEXT$__last"), last_ends[] __asm("section$end$__TEXT$__last");
door enter;

// The way into an image. It gets its four words and a stack, and every other register is empty, the vector ones too.
// But for x16, where the image itself is, x18, which is macOS' own, and x30, the way back.
__asm__(".section __TEXT,__last,regular,pure_instructions\n.p2align 14\n.private_extern _enter\n.globl _enter\n.arch_extension fp\n.arch_extension simd\n_enter:\n"
    " stp x29, x30, [sp, #-96]!\n stp x19, x20, [sp, #16]\n stp x21, x22, [sp, #32]\n stp x23, x24, [sp, #48]\n stp x25, x26, [sp, #64]\n stp x27, x28, [sp, #80]\n"
    ".irp r, 4,5,6,7,8,9,10,11,12,13,14,15,17,19,20,21,22,23,24,25,26,27,28,29\n mov x\\r, xzr\n .endr\n"
    ".irp r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31\n movi v\\r\\().2d, #0\n .endr\n"
    " msr fpcr, xzr\n msr fpsr, xzr\n msr tpidr_el0, xzr\n ldr x16, [x0, #32]\n blr x16\n"
    " ldp x19, x20, [sp, #16]\n ldp x21, x22, [sp, #32]\n ldp x23, x24, [sp, #48]\n ldp x25, x26, [sp, #64]\n ldp x27, x28, [sp, #80]\n"
    " ldp x29, x30, [sp], #96\n ret\n.text");
HERE static long sys(long n, long a, long b, long c) {
    register long x16 __asm__("x16") = n, x0 __asm__("x0") = a, x1 __asm__("x1") = b, x2 __asm__("x2") = c;
    unsigned char bad;
    __asm__ volatile("svc #0x80" : "+r"(x0), "+r"(x1), "=@cccs"(bad) : "r"(x16), "r"(x2) : "x17", "memory");
    return bad ? -x0 : x0;
}

HERE static void quit(int code) { for (;;) sys(SYS_exit, code, 0, 0); }
// Here the kernel itself goes when something crashes, and not first through a library, which looks for things that are gone by then.
HERE static void died(void *handler, int style, int signal, siginfo_t *info, void *more) { (void)handler; (void)style; (void)signal; (void)info; (void)more; quit(SILENT); }
HERE static void hear(uint8_t *b, size_t n) {
    while (n) {
        long k = sys(SYS_read, 0, (long)b, (long)n);
        if (k <= 0) quit(SILENT);
        b += k; n -= (size_t)k;
    }
}
HERE static void tell(const uint8_t *b, size_t n) {
    while (n) {
        long k = sys(SYS_write, 1, (long)b, (long)n);
        if (k <= 0) quit(SILENT);
        b += k; n -= (size_t)k;
    }
}
// One frame: the length of what follows, its kind, its bytes. Nothing comes after it, so this ends the process.
HERE static void say(const struct begin *d, uint32_t kind, const uint8_t *b, size_t n) {
    (void)d;
    if (n > ANSWER_MOST) n = ANSWER_MOST + 1;              // enough for the daemon to say what is wrong
    struct { uint32_t len; uint8_t kind; } __attribute__((packed)) head = { (uint32_t)n + 1, (uint8_t)kind };
    tell((const uint8_t *)&head, sizeof head);
    tell(b, n);
    quit(0);
}
HERE static _Noreturn void last(struct plan *p) {
    // The wall is up. What macOS does not give back, it keeps: that is no way out.
    for (uint32_t i = 0; i < p->pieces; i++) sys(SYS_munmap, (long)p->gone[i].at, (long)p->gone[i].n, 0);
    // And it holds: these two are answered in every process that has none.
    if (sys(SYS_getppid, 0, 0, 0) >= 0 || sys(SYS_close, 0, 0, 0) >= 0) quit(NO_WALL);
    const uint8_t up = 'W';
    tell(&up, 1);
    p->begin.quit = quit;
    p->begin.say = say;
    uint32_t n[2];
    hear((uint8_t *)n, sizeof n);
    size_t all = (size_t)n[0] + n[1], room = (all + 63) & ~(size_t)63;
    if (room > p->begin.size / 4) quit(SILENT);
    uint8_t *in = p->begin.room;
    hear(in, all);
    p->begin.room += room; p->begin.size -= room;
    p->door(&p->begin, in, n[0], n[1]);
    quit(SILENT);
    __builtin_unreachable();
}

// ---------------------------------------------------------------- before that

static _Noreturn void refuse(int step) { _exit(NO_WALL + 16 * step); }

// Stands in the place of an image when there is none.
static void manifest(const struct begin *d, const uint8_t *in, size_t name, size_t n) {
    static uint8_t out[8 * KB];
    size_t k = plug_manifest(in + name, n, out, sizeof out);
    d->say(d, k > 1 ? 'T' : k ? 'N' : 'F', out, k > 1 ? k : 0);       // N: it is for a newer Yobu
}
// The first call of Blood's code asks macOS for the memory that each thread has of its own, and behind the wall there is none to get.
static void warm(void) {
    static const char some[] = "{\"yobu\":1,\"id\":\"a.b\",\"name\":\"\\u0041\",\"by\":\"B\",\"version\":\"0.1.0\",\"about\":\"C\",\"icon\":\"text\",\"list\":\"items.tsv\"}";
    static uint8_t out[8 * KB];
    plug_manifest((const uint8_t *)some, sizeof some - 1, out, sizeof out);
    plug_manifest((const uint8_t *)"{", 1, out, sizeof out);
}

// As `yobu plugin build` writes it (host.c has the same).
struct image { char magic[4]; uint32_t cpu, entry, code, data, travels, memory, places; uint32_t place[]; };
#define PAGE 16384u
#define IMAGE_MOST (4 * MB)
#define CPU 183
static int fits(void) { return 1; }  // the first of Apple's has more than images are built for

// What is looked at from here on is a copy in the memory of this process alone, whatever happens to the file.
static const uint8_t *copied(int from, size_t *n) {
    struct stat s;
    if (fstat(from, &s) || !S_ISREG(s.st_mode) || s.st_size < PAGE || s.st_size > (off_t)IMAGE_MOST) _exit(CHANGED);
    *n = (size_t)s.st_size;
    uint8_t *to = mmap(NULL, *n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (to == MAP_FAILED) refuse(1);
    for (size_t at = 0; at < *n;) {
        ssize_t k = pread(from, to + at, *n - at, (off_t)at);
        if (k <= 0) _exit(CHANGED);
        at += (size_t)k;
    }
    return to;
}
static const struct image *checked(const uint8_t *file, size_t n) {
    const struct image *h = (const void *)file;
    if (memcmp(h->magic, "YPI2", 4) || h->cpu != CPU || h->memory > 4 * IMAGE_MOST || h->travels > h->memory || h->data > h->travels
        || h->code > h->data || h->entry < h->code || h->entry >= h->data || (h->code | h->data | h->memory) % PAGE
        || h->places > (PAGE - sizeof *h) / 4 || n != PAGE + (size_t)h->travels) refuse(2);
    for (uint32_t i = 0; i < h->places; i++) if (h->place[i] < h->data || h->place[i] > h->memory - 8) refuse(2);
    return h;
}
// Three kinds of memory: what comes before its code can only be read, its code can never be written, its data never be run.
static door *lay(const uint8_t *file, const struct image *h, uint8_t *to) {
    memcpy(to, file + PAGE, h->travels);
    for (uint32_t i = 0; i < h->places; i++) {
        uint64_t v;
        memcpy(&v, to + h->place[i], 8);
        v += (uintptr_t)to;
        memcpy(to + h->place[i], &v, 8);
    }
    __builtin___clear_cache((char *)to + h->code, (char *)to + h->data);
    if ((h->code && mprotect(to, h->code, PROT_READ)) || mprotect(to + h->code, h->data - h->code, PROT_READ | PROT_EXEC)) refuse(3);
    return (door *)(void *)(to + h->entry);
}

// Every signal does what it does in a new program, and none is held back. Then the ones of a crash end the process, on a stack of their
// own: on its own way macOS would write a report with the memory of the plugin in it.
static void signals(uint8_t *stack) {
    sigset_t none;
    sigemptyset(&none);
    for (int s = 1; s < NSIG; s++) if (s != SIGKILL && s != SIGSTOP) signal(s, SIG_DFL);
    const stack_t own = { .ss_sp = stack, .ss_size = 64 * KB };
    if (sigprocmask(SIG_SETMASK, &none, NULL) || sigaltstack(&own, NULL)) refuse(4);
    const struct __sigaction end = { .__sigaction_u = { .__sa_handler = (void (*)(int))(uintptr_t)8 }, .sa_tramp = (void *)died, .sa_flags = SA_ONSTACK };
    const int crash[] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP, SIGSYS };
    for (int i = 0; i < 6; i++) if (sys(SYS_sigaction, crash[i], (long)&end, 0)) refuse(4);
}

static void only_two(void) {
    static struct proc_fdinfo open[4096];
    int n = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, open, sizeof open);
    if (n <= 0 || (size_t)n >= sizeof open) refuse(5);
    for (int i = 0; i < n / (int)sizeof *open; i++) if (open[i].proc_fd > 1) close(open[i].proc_fd);
}

// Everything that this process has for itself, but for `keep`. The system's libraries lie in a piece that all processes share.
static void given_back(struct plan *p, const struct piece *keep, int keeps) {
    size_t shared_n = 0;
    extern const void *_dyld_get_shared_cache_range(size_t *n);
    const uintptr_t shared = (uintptr_t)_dyld_get_shared_cache_range(&shared_n);
    mach_vm_address_t at = 0;
    for (;;) {
        mach_vm_size_t n = 0;
        natural_t depth = 0;
        vm_region_submap_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (mach_vm_region_recurse(mach_task_self(), &at, &n, &depth, (vm_region_recurse_info_t)&info, &count) != KERN_SUCCESS) break;
        uintptr_t from = at, to = at + n;
        at += n;
        if (info.is_submap || (from < shared + shared_n && to > shared) || from < PAGE) continue;
        for (int i = 0; i < keeps && from < to; i++) {
            const uintptr_t a = keep[i].at, b = a + keep[i].n;      // in the order of their addresses
            if (b <= from || a >= to) continue;
            if (a > from && p->pieces < 1024) p->gone[p->pieces++] = (struct piece){ from, a - from };
            from = b;
        }
        if (from < to && p->pieces < 1024) p->gone[p->pieces++] = (struct piece){ from, to - from };
    }
}

extern int sandbox_apply(struct yobu_rules *, const char *trace);
// The rules in the kernel's own form, when the daemon has given them.
static int ready_made(void) {
    static unsigned char bytes[16 * KB];
    const char *hex = getenv("RULES");
    size_t n = hex ? strlen(hex) : 0;
    if (!n || n % 2 || n / 2 > sizeof bytes) return 0;
    for (size_t i = 0; i < n; i++) {
        const int c = hex[i], v = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
        if (v < 0) return 0;
        bytes[i / 2] = (unsigned char)(bytes[i / 2] << 4 | v);
    }
    struct yobu_rules r = { NULL, bytes, n / 2 };
    return !sandbox_apply(&r, NULL);
}

int main(int argc, char **argv) {
    const int image = argc == 3 + 1 && !strcmp(argv[1], "once");
    if (!image && argc != 2) refuse(6);
    const struct rlimit none = { 0, 0 }, second = { 1, 1 };
    if (setrlimit(RLIMIT_CORE, &none) || setrlimit(RLIMIT_CPU, &second)) refuse(7);
    ptrace(PT_DENY_ATTACH, 0, 0, 0);
    struct stat s;
    for (int fd = 0; fd < 2; fd++) if (fstat(fd, &s) || !(S_ISFIFO(s.st_mode) || S_ISSOCK(s.st_mode))) refuse(8);

    const uint8_t *file = NULL;
    const struct image *h = NULL;
    if (image) {
        size_t n;
        if (!fits()) _exit(WRONG_CPU);
        file = copied(3, &n);
        if (!plug_allowed(file, n, (const uint8_t *)argv[2], strlen(argv[2]))) _exit(CHANGED);
        h = checked(file, n);
    }
    const size_t body = h ? h->memory : 0, all = HOLE + STACK + body + ROOM;
    uint8_t *hole = mmap(NULL, all, PROT_NONE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0);
    if (hole == MAP_FAILED || mprotect(hole + HOLE, all - HOLE, PROT_READ | PROT_WRITE)) refuse(9);
    uint8_t *top = hole + HOLE + STACK;
    struct plan *p = (struct plan *)(void *)(top - ((sizeof *p + 63) & ~63ul));
    p->image = h ? lay(file, h, top) : NULL;
    p->door = h ? enter : manifest;
    if (!h) warm();
    p->begin.room = top + body;
    p->begin.size = ROOM;

    only_two();
    signals(hole + HOLE);
    if (getppid() != atoi(argv[argc - 1])) refuse(10);
    if (image) {
        // As late as may be: what comes after this is in the memory of the libraries at most.
        const uintptr_t from = (uintptr_t)last_begins & ~(uintptr_t)(PAGE - 1), to = ((uintptr_t)last_ends + PAGE - 1) & ~(uintptr_t)(PAGE - 1);
        struct piece keep[2] = { { (uintptr_t)hole, all }, { from, to - from } };
        if (keep[1].at < keep[0].at) { const struct piece k = keep[0]; keep[0] = keep[1]; keep[1] = k; }
        given_back(p, keep, 2);
    }
    char *why = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (!ready_made() && sandbox_init(YOBU_RULES, 0, &why)) refuse(11);
#pragma clang diagnostic pop
    register struct plan *x0 __asm__("x0") = p;
    __asm__ volatile("mov sp, %0\n mov x29, xzr\n blr %1\n brk #0" :: "r"(p), "r"(last), "r"(x0) : "memory", "x30");
    __builtin_unreachable();
}
