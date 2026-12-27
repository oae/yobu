// The last page: all that stays of the program when an image gets its turn. It gives the rest back, raises the wall, and
// only then calls the image for the first time. Nothing here may need anything that lies outside of this file, so it is
// built without the C library and without the guard of the stack; build-plug.sh looks that it asks for nothing.
#include "last.h"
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

HERE _Noreturn void last(struct plan *p) {
    for (uint32_t i = 0; i < p->pieces; i++) if (sys(SYS_munmap, (long)p->gone[i].at, (long)p->gone[i].n, 0)) quit(NO_WALL);
    if (sys(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, (long)&p->wall)) quit(NO_WALL);
    const uint8_t up = 'W';
    tell(&up, 1);
    p->begin.quit = quit;
    p->begin.say = p->question ? say_awake : say_once;
    if (p->question) awake(p); else once(p);
    quit(SILENT);
    __builtin_unreachable();
}
