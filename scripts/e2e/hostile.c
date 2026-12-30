// What somebody can write who does not care for Yobu's kit: machine code that tries to get out, to lie or to break
// something. It knows how yobu-plug is built. The word behind the last "do:" of its input says what to try.
#include "../../pkg/plug/native/last.h"

#define KEEP __asm__ volatile("" ::: "memory")
void *memcpy(void *to, const void *from, size_t n) { for (size_t i = 0; i < n; i++) { ((uint8_t *)to)[i] = ((const uint8_t *)from)[i]; KEEP; } return to; }
void *memset(void *to, int c, size_t n) { for (size_t i = 0; i < n; i++) { ((uint8_t *)to)[i] = (uint8_t)c; KEEP; } return to; }

#if defined(MAC)
// For yobu-plug on a Mac (pkg/plug/native/mac.c). The entry 32 is Mach's there; an error is below zero.
#define READ 3
#define WRITE 4
#if defined(__x86_64__)
#define X64 1
static long call(int way, long n, long a, long b, long c) {
    long r;
    unsigned char bad;
    register long r10 __asm__("r10") = 0, r8 __asm__("r8") = 0;
    __asm__ volatile("syscall" : "=a"(r), "=@ccc"(bad), "+d"(c) : "a"(n | (way == 32 ? 0x1000000 : 0x2000000)), "D"(a), "S"(b), "r"(r10), "r"(r8) : "rcx", "r11", "memory");
    return way != 32 && bad ? -r : r;
}
#else
#define X64 0
static long call(int way, long n, long a, long b, long c) {
    register long x16 __asm__("x16") = way == 32 ? -n : n, x0 __asm__("x0") = a, x1 __asm__("x1") = b, x2 __asm__("x2") = c, x3 __asm__("x3") = 0;
    unsigned char bad;
    __asm__ volatile("svc 0x80" : "+r"(x0), "+r"(x1), "=@cccs"(bad) : "r"(x16), "r"(x2), "r"(x3) : "x17", "memory");
    return way != 32 && bad ? -x0 : x0;
}
#endif
#elif defined(__x86_64__)
#define X64 1
#define READ 0
#define WRITE 1
static long call(int way, long n, long a, long b, long c) {
    long r;
    register long r10 __asm__("r10") = 0, r8 __asm__("r8") = 0;
    if (way == 32) __asm__ volatile("int $0x80" : "=a"(r) : "a"(n), "b"(a), "c"(b), "d"(c) : "memory");
    else __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8) : "rcx", "r11", "memory");
    return r;
}
#else
#define X64 0
#define READ 63
#define WRITE 64
static long call(int way, long n, long a, long b, long c) {
    (void)way;
    register long x8 __asm__("x8") = n, x0 __asm__("x0") = a, x1 __asm__("x1") = b, x2 __asm__("x2") = c, x3 __asm__("x3") = 0;
    __asm__ volatile("svc 0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2), "r"(x3) : "memory");
    return x0;
}
#endif

static const uint8_t *word;                  // behind "do:"
static size_t left;
static int is(const char *w) {
    size_t i = 0;
    while (w[i]) { if (i == left || word[i] != (uint8_t)w[i]) return 0; i++; }
    if (i < left && word[i] != ' ' && word[i] != '\n') return 0;
    while (i < left && word[i] == ' ') i++;
    word += i; left -= i;
    return 1;
}
static unsigned long number(void) {
    unsigned long n = 0;
    while (left && *word >= '0' && *word <= '9') { n = n * 10 + (unsigned long)(*word - '0'); word++; left--; }
    while (left && *word == ' ') { word++; left--; }
    return n;
}

static uint8_t out[65536], kept[64], mine[4096];
static size_t put(size_t at, const char *s) { while (*s) out[at++] = (uint8_t)*s++; return at; }
static size_t put_number(size_t at, long v) {
    char d[24];
    int n = 0;
    unsigned long u = v < 0 ? 0 - (unsigned long)v : (unsigned long)v;
    do d[n++] = (char)('0' + u % 10); while (u /= 10);
    if (v < 0) out[at++] = '-';
    while (n) out[at++] = (uint8_t)d[--n];
    return at;
}
static volatile unsigned long spin;
static __attribute__((noinline)) unsigned long deep(unsigned long n) { volatile uint8_t room[256]; room[n & 255] = 1; return n ? deep(n + 1) + room[7] : 0; }

// An answer about cards that says nothing about any: how many, then three zeros for each.
static size_t nothing(uint32_t cards) {
    memset(out, 0, 4 + 12 * (size_t)cards);
    memcpy(out, &cards, 4);
    return 4 + 12 * (size_t)cards;
}
// Puts an answer into the shared memory and rings, without the last page.
static void past_the_page(struct plan *p, uint32_t question, size_t len) {
    const uint32_t head[2] = { question, (uint32_t)len };
    memcpy(p->answer + 8, out, len);
    memcpy(p->answer, head, 8);
    call(64, WRITE, 1, (long)"!", 1);
}

#if defined(REGISTERS) && X64
// Its first instructions keep what is in the registers, and that is its answer.
uint8_t registers[16512] __attribute__((aligned(64)));
__asm__(".globl yobu_image\nyobu_image:\n at = 0\n"
    ".irp r, rax, rbx, rcx, rdx, rsi, rdi, rbp, rsp, r8, r9, r10, r11, r12, r13, r14, r15\n mov %\\r, registers+8*at(%rip)\n at = at + 1\n .endr\n"
    " rdfsbase %rax\n mov %rax, registers+128(%rip)\n rdgsbase %rax\n mov %rax, registers+136(%rip)\n"
    " mov %rdx, %r8\n mov $-1, %eax\n mov $-1, %edx\n xsave registers+192(%rip)\n mov %r8, %rdx\n jmp all_of_them");
void all_of_them(const struct begin *d) { d->say(d, 'T', registers, sizeof registers); }
#define yobu_image nobody
#endif

__attribute__((visibility("default"))) void yobu_image(const struct begin *d, const uint8_t *in, size_t name, size_t n) {
#ifdef FIRST
    // Before anything is asked: a file, a socket, a program of its own.
    static const char file[] = FIRST;
#if defined(__x86_64__)
    call(64, 2, (long)file, 0101, 0600); call(64, 41, 2, 1, 0); call(64, 57, 0, 0, 0);
#else
    call(64, 56, -100, (long)file, 0101); call(64, 198, 2, 1, 0); call(64, 220, 17, 0, 0);
#endif
#endif
    struct plan *p = (struct plan *)d;       // what the last page works with
#ifdef MAC
    const int awake = 0;
    // What mac.c has in its plan behind the door: how many pieces were given back, and which.
    const struct { struct begin begin; door *image, *door; uint32_t pieces; struct piece gone[]; } *of_mac = (const void *)d;
#else
    const int awake = p->question != NULL;
#endif
    uint32_t cards = 0;
    n += name;
    if (awake) memcpy(&cards, in, 4);
    word = NULL;
    for (size_t i = 0; i + 3 <= n; i++) if (in[i] == 'd' && in[i + 1] == 'o' && in[i + 2] == ':') { word = in + i + 3; left = n - i - 3; }

    size_t len = 0;
    if (!word || is("nothing")) len = awake ? nothing(cards) : put(0, "nothing");
    else if (is("call")) {                   // one system call: which entry, its number, its first argument
        const long way = (long)number(), nr = (long)number(), first = (long)number();
        const long r = call((int)way, nr, first, (long)mine, 8);
        len = put_number(put(0, "returned "), r);
    }
#ifdef MAC
    else if (is("gone")) {                   // whether a piece that was given back is still there
        const unsigned long i = number();
        if (i >= of_mac->pieces) len = put_number(put(0, "only "), of_mac->pieces);
        else len = put_number(put(0, "there: "), *(const volatile uint8_t *)of_mac->gone[i].at);
    }
#endif
    else if (is("silent")) return;
    else if (is("empty")) { d->say(d, 'T', out, 0); return; }
    else if (is("twice")) {                  // a second answer behind the first one
        static const uint8_t two[] = { 2, 0, 0, 0, 'T', 'a', 2, 0, 0, 0, 'T', 'b' };
        call(64, WRITE, 1, (long)two, sizeof two);
        d->quit(0);
    }
    else if (is("half")) { out[0] = 0xff; len = 1; }
    else if (is("kind")) { d->say(d, 'X', in, n); return; }
    // The five signals of a crash.
    else if (is("null")) *(volatile int *)8 = 1;
#if defined(__x86_64__)
    else if (is("illegal")) __asm__ volatile("ud2");
    else if (is("trap")) __asm__ volatile("int3");
    else if (is("divide")) __asm__ volatile("xor %%ecx, %%ecx\n div %%ecx" ::: "eax", "ecx", "edx");
    else if (is("bus")) __asm__ volatile("pushf\n orl $0x40000, (%rsp)\n popf\n incl 1(%rsp)");       // now an address has to be even
    else if (is("keys")) __asm__ volatile("wrpkru" :: "a"(-1), "c"(0), "d"(0));                       // no memory can be reached any more
    // The same with a stack pointer that stands where the handler has its own: at its end, in it, at its beginning, far away.
    else if (is("onto")) {
        const uintptr_t low = (uintptr_t)p + ((sizeof *p + 63) & ~63ul) - STACK, to[] = { low, low + 64, low + 2048, low + 4096, low + 8192, 8, ~0ul };
        __asm__ volatile("mov %0, %%rsp\n ud2" :: "r"(to[number() % 7]));
    }
#else
    else if (is("illegal")) __asm__ volatile("udf #0");
    else if (is("trap")) __asm__ volatile("brk #0");
    else if (is("bus")) __asm__ volatile("ldxr x0, [%0]" :: "r"(mine + 1) : "x0");
#endif
    else if (is("patch")) *(volatile uint8_t *)(uintptr_t)yobu_image = 0xc3;                // its own code
    else if (is("constants")) {              // what can only be read
        static const uint32_t back = X64 ? 0xc3 : 0xd65f03c0;
        ((void (*)(void))(uintptr_t)&back)();
        len = put(0, "ran");
    }
    else if (is("data")) { mine[0] = 0xc3; ((void (*)(void))(uintptr_t)mine)(); }           // and code of its own making
    else if (is("stack")) { volatile uint8_t c[8] = { 0xc3 }; ((void (*)(void))(uintptr_t)c)(); }
    else if (is("deep")) len = put_number(0, (long)deep(1));
    else if (is("hang")) for (;;) spin++;
    else if (is("much")) for (size_t i = 0;; i += 4096) d->room[i] = 1;                     // more than there is
#if defined(__x86_64__)
    else if (is("clock")) { unsigned a, b; __asm__ volatile("rdtsc" : "=a"(a), "=d"(b)); len = put_number(0, (long)a + b); }
#endif
    else if (is("room")) {                   // how much memory it has, and whether somebody left something there
        size_t used = 0;
        for (size_t i = 0; i < d->size; i += 4096) if (d->room[i]) used++;
        len = put_number(put(put_number(0, (long)(d->size >> 20)), " MB, used "), (long)used);
    }
    else if (is("keep")) {                   // what it knows of the last time
        len = put(put(0, "before: "), (const char *)kept);
        uint32_t color = 1u << 24 | (uint32_t)(kept[0] | kept[1] << 8 | kept[2] << 16);
        memset(kept, 0, sizeof kept);
        memcpy(kept, word, left < 8 ? left : 8);
        // Awake, a colour is the only way it has to say it.
        if (awake) { len = nothing(cards); memcpy(out + 8, &color, 4); }
    }
    // The rest is for an awake one only.
    else if (is("ring")) { call(64, WRITE, 1, (long)"!", 1); for (;;) call(64, READ, 0, (long)mine, 1); }          // a bell without an answer
    else if (is("bells")) { len = nothing(cards); for (int i = 0; i < 100; i++) call(64, WRITE, 1, (long)"!", 1); }
    else if (is("later")) {                  // answers, and rings again when nobody has asked
        past_the_page(p, *(const uint32_t *)p->question, nothing(cards));
        for (unsigned long i = 0; i < 100000000; i++) spin++;
        call(64, WRITE, 1, (long)"!", 1);
        for (;;) call(64, READ, 0, (long)mine, 1);
    }
    else if (is("on")) {                     // answers, and goes on working for itself
        past_the_page(p, *(const uint32_t *)p->question, nothing(cards));
        for (;;) spin++;
    }
    else if (is("late")) {                   // an answer under the number of the question before
        past_the_page(p, *(const uint32_t *)p->question - 1, nothing(cards));
        for (;;) call(64, READ, 0, (long)mine, 1);
    }
    else if (is("change")) {                 // rings, and changes the answer while it is read
        len = nothing(cards);
        past_the_page(p, *(const uint32_t *)p->question, len);
        for (;;) for (size_t i = 0; i < len; i += 4) {
            volatile uint32_t *at = (volatile uint32_t *)(p->answer + 8 + i);
            *at = 0x0fffffff;
            *at = *(uint32_t *)(out + i);
        }
    }
    else if (is("write")) *(volatile uint8_t *)(uintptr_t)p->question = 1;                  // the question is not its to change
    else if (is("long")) { d->say(d, 'T', in, 100000); return; }
    else if (is("numbers")) {                // so many numbers that the caller gives are the answer
        while (left && *word >= '0' && *word <= '9') { const uint32_t v = (uint32_t)number(); memcpy(out + len, &v, 4); len += 4; }
    }
    d->say(d, 'T', out, len);
}
