// The last page: all that stays of the program when an image gets its turn. It gives the rest back, raises the wall, and
// only then calls the image for the first time. Nothing here may need anything that lies outside of this file, so it is
// built without the C library and without the guard of the stack; build-plug.sh looks that it asks for nothing.
#include "last.h"
#include <errno.h>
#include <linux/seccomp.h>
#include <sys/syscall.h>

#define HERE __attribute__((section("lastpage")))
__asm__(".section lastpage, \"ax\"\n.balign 4096\n.previous");       // it begins with a page

#if defined(__x86_64__)
HERE static long sys(long n, long a, long b, long c) {
    long r;
    __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
    return r;
}
#elif defined(__aarch64__)
HERE static long sys(long n, long a, long b, long c) {
    register long x8 __asm__("x8") = n, x0 __asm__("x0") = a, x1 __asm__("x1") = b, x2 __asm__("x2") = c;
    __asm__ volatile("svc 0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2) : "memory");
    return x0;
}
#endif

HERE static void quit(int code) { for (;;) sys(SYS_exit_group, code, 0, 0); }
HERE void died(int signal) { (void)signal; quit(SILENT); }

// The way into an image. It gets its four words and a stack, and every other register is empty, the vector ones too: what
// the program did with them before is not for a plugin.
_Static_assert(offsetof(struct plan, image) == 32, "enter: takes it from there");
#if defined(__x86_64__)
// All that `xrstor` knows of goes back to how it is in a new process, but for the keys of the memory (bit 9), and the tiles of Intel's
// AMX (bit 18): Linux keeps these locked until a program asks for them, which ends whoever touches them. So nobody has left anything there.
__asm__(".pushsection lastpage, \"ax\"\n"
    ".balign 64\nempty: .skip 24\n .long 0x1f80\n .skip 548\n"
    ".globl enter\nenter:\n"
    ".irp r, rbx, rbp, r12, r13, r14, r15\n push %\\r\n .endr\n"
    " sub $8, %rsp\n mov %rdx, %r8\n mov $-1, %edx\n mov $~0x40200, %eax\n xrstor empty(%rip)\n mov %r8, %rdx\n"
    ".irp r, eax, ebx, ebp, r8d, r9d, r10d, r11d, r12d, r13d, r14d, r15d\n xor %\\r, %\\r\n .endr\n"
    " call *32(%rdi)\n add $8, %rsp\n"
    ".irp r, r15, r14, r13, r12, rbp, rbx\n pop %\\r\n .endr\n"
    " ret\n.popsection");
#elif defined(__aarch64__)
// But for x16, where the image itself is, and x30, the way back.
__asm__(".pushsection lastpage, \"ax\"\n"
    ".globl enter\nenter:\n stp x29, x30, [sp, #-96]!\n"
    " stp x19, x20, [sp, #16]\n stp x21, x22, [sp, #32]\n stp x23, x24, [sp, #48]\n stp x25, x26, [sp, #64]\n stp x27, x28, [sp, #80]\n"
    ".irp r, 4,5,6,7,8,9,10,11,12,13,14,15,17,18,19,20,21,22,23,24,25,26,27,28,29\n mov x\\r, xzr\n .endr\n"
    ".irp r, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31\n movi v\\r\\().2d, #0\n .endr\n"
    " msr fpcr, xzr\n msr fpsr, xzr\n msr tpidr_el0, xzr\n ldr x16, [x0, #32]\n blr x16\n"
    " ldp x19, x20, [sp, #16]\n ldp x21, x22, [sp, #32]\n ldp x23, x24, [sp, #48]\n ldp x25, x26, [sp, #64]\n ldp x27, x28, [sp, #80]\n"
    " ldp x29, x30, [sp], #96\n ret\n.popsection");
#endif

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
HERE static void say_once(const struct begin *d, uint32_t kind, const uint8_t *b, size_t n) {
    (void)d;
    if (n > ANSWER_MOST) n = ANSWER_MOST + 1;              // enough for the daemon to say what is wrong
    struct { uint32_t len; uint8_t kind; } __attribute__((packed)) head = { (uint32_t)n + 1, (uint8_t)kind };
    tell((const uint8_t *)&head, sizeof head);
    tell(b, n);
    quit(0);
}
HERE static void once(struct plan *p) {
    uint32_t n[2];
    hear((uint8_t *)n, sizeof n);
    size_t all = (size_t)n[0] + n[1], room = (all + 63) & ~(size_t)63;
    if (room > p->begin.size / 4) quit(SILENT);
    uint8_t *in = p->begin.room;
    hear(in, all);
    p->begin.room += room; p->begin.size -= room;
    p->door(&p->begin, in, n[0], n[1]);
}

// A shared piece: the number of the question, a length, that many bytes.
HERE static void say_awake(const struct begin *d, uint32_t kind, const uint8_t *b, size_t n) {
    struct plan *p = (struct plan *)d;
    if (kind != 'T' || n > ANSWER_ROOM - 8) quit(SILENT);
    for (size_t i = 0; i < n; i++) p->answer[8 + i] = b[i];
    *(uint32_t *)(p->answer + 4) = (uint32_t)n;
    p->said = 1;
}
HERE static void awake(struct plan *p) {
    uint8_t bell;
    while (sys(SYS_read, 0, (long)&bell, 1) == 1) {
        const uint32_t *q = (const uint32_t *)p->question;
        if (q[1] > QUESTION_ROOM - 8) quit(SILENT);
        p->said = 0;
        p->door(&p->begin, p->question + 8, 0, q[1]);
        if (!p->said) return;
        *(uint32_t *)p->answer = q[0];
        tell(&bell, 1);
    }
    quit(0);                                               // nobody is there to ask any more
}

// Gives back everything from there on. Where the addresses end differs from kernel to kernel, and one answers EINVAL when
// it is asked for more than it has: so this begins above all of them. x86 leaves the last page out.
HERE static long the_rest(uintptr_t at) {
    long no = -EINVAL;
    for (uintptr_t end = 1ul << 56; no == -EINVAL && end > at; end /= 2) {
        no = sys(SYS_munmap, (long)at, (long)(end - at), 0);
        if (no == -EINVAL) no = sys(SYS_munmap, (long)at, (long)(end - 4096 - at), 0);
    }
    return no;
}

HERE _Noreturn void last(struct plan *p) {
    for (uint32_t i = 0; i < p->pieces; i++) {
        const struct piece g = p->gone[i];
        if (g.n ? sys(SYS_munmap, (long)g.at, (long)g.n, 0) : the_rest(g.at)) quit(NO_WALL);
    }
#if defined(__x86_64__)
    if (p->image && sys(SYS_arch_prctl, 0x1002 /* ARCH_SET_FS */, 0, 0)) quit(NO_WALL);       // it pointed into the program
#endif
    if (sys(SYS_seccomp, SECCOMP_SET_MODE_FILTER, SECCOMP_FILTER_FLAG_TSYNC, (long)&p->wall)) quit(NO_WALL);
    const uint8_t up = 'W';
    tell(&up, 1);
    p->begin.quit = quit;
    p->begin.say = p->question ? say_awake : say_once;
    if (p->question) awake(p); else once(p);
    quit(SILENT);
    __builtin_unreachable();
}
