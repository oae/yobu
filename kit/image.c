// What an image has in the place of an operating system. Blood's runtime asks one for memory, for the time, for files and
// for threads. An image cannot ask anybody: it gets one piece of memory when it is called, and to everything else the
// answer here is "there is none". `yobu plugin build` links this into every image, for both processors.
#include <stddef.h>
#include <stdint.h>

#define ENOMEM 12
#define ENOSYS 38

// Door 1, as native/last.h of yobu-plug has it.
struct begin {
    uint8_t *room;
    size_t size;
    void (*say)(const struct begin *, uint32_t kind, const uint8_t *, size_t);
    void (*quit)(int);
};
static const struct begin *begin;

// How an image ends that cannot go on.
#define TRAP 70                      // a mistake that Blood found: an index behind the end, a number that is too large
#define FULL 71                      // no more memory
static _Noreturn void quit(int code) { begin->quit(code); __builtin_trap(); }

// ---------------------------------------------------------------- bytes
// The compiler may turn a loop into a call of the function it stands in. `keep` forbids that.

#define keep __asm__ volatile("" ::: "memory")
typedef uint64_t __attribute__((aligned(1), may_alias)) word;
typedef uint8_t __attribute__((vector_size(16), aligned(1), may_alias)) wide;

void *memcpy(void *restrict to, const void *restrict from, size_t n) {
    uint8_t *a = to;
    const uint8_t *b = from;
#if defined(__x86_64__)
    if (n >= 512) { __asm__ volatile("rep movsb" : "+D"(a), "+S"(b), "+c"(n) :: "memory"); return to; }
#endif
    if (n >= 16) {
        for (size_t i = 0; i + 16 <= n; i += 16) { *(wide *)(a + i) = *(const wide *)(b + i); keep; }
        *(wide *)(a + n - 16) = *(const wide *)(b + n - 16);
    } else if (n >= 8) {
        const word first = *(const word *)b, end = *(const word *)(b + n - 8);
        *(word *)a = first; *(word *)(a + n - 8) = end;
    } else for (size_t i = 0; i < n; i++) { a[i] = b[i]; keep; }
    return to;
}
void *memmove(void *to, const void *from, size_t n) {
    uint8_t *a = to;
    const uint8_t *b = from;
    // Each step reads before it writes, so it does not matter how close the two are.
    if (a <= b || a >= b + n) {
        size_t i = 0;
        for (; i + 16 <= n; i += 16) { *(wide *)(a + i) = *(const wide *)(b + i); keep; }
        for (; i < n; i++) { a[i] = b[i]; keep; }
    } else {
        for (; n >= 16; n -= 16) { *(wide *)(a + n - 16) = *(const wide *)(b + n - 16); keep; }
        while (n) { n--; a[n] = b[n]; keep; }
    }
    return to;
}
void *memset(void *to, int c, size_t n) {
    uint8_t *a = to;
#if defined(__x86_64__)
    if (n >= 256) { __asm__ volatile("rep stosb" : "+D"(a), "+c"(n) : "a"(c) : "memory"); return to; }
#endif
    size_t i = 0;
    const uint8_t x = (uint8_t)c;
    const wide all = { x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x };
    for (; i + 16 <= n; i += 16) { *(wide *)(a + i) = all; keep; }
    for (; i < n; i++) { a[i] = x; keep; }
    return to;
}
int memcmp(const void *x, const void *y, size_t n) {
    const uint8_t *a = x, *b = y;
    size_t i = 0;
    while (i + 8 <= n && *(const word *)(a + i) == *(const word *)(b + i)) i += 8;
    for (; i < n; i++) if (a[i] != b[i]) return a[i] - b[i];
    return 0;
}
int bcmp(const void *a, const void *b, size_t n) { return memcmp(a, b, n); }
void *memchr(const void *s, int c, size_t n) {
    const uint8_t *a = s;
    for (size_t i = 0; i < n; i++) if (a[i] == (uint8_t)c) return (void *)(a + i);
    return NULL;
}
size_t strlen(const char *s) {
    size_t n = 0;
    while (s[n]) { n++; keep; }
    return n;
}

// ---------------------------------------------------------------- memory
// Blocks have 2^n or 1.5 * 2^n bytes and lie one behind the other. A free one goes into the list of its size, and a large
// one that is the last goes back. Memory that was never given out is still zero.

static uint8_t *next, *end, *fresh;                       // from `fresh` on nothing was ever used
typedef struct { size_t size; long list; } Head;          // before every block
typedef struct Free { struct Free *next; } Free;
static Free *lists[128];
#define LARGE 65536u

static size_t rounded(size_t n, long *list) {
    const int b = n <= 32 ? 5 : 64 - __builtin_clzl(n - 1);
    const size_t all = (size_t)1 << b, most = all / 4 * 3;
    *list = 2 * b;
    if (n > most || most < 48) return all;
    *list += 1;
    return most;
}
static void *cut(size_t n, size_t edge) {
    uint8_t *p = (uint8_t *)(((uintptr_t)next + sizeof(Head) + edge - 1) & ~(uintptr_t)(edge - 1));
    if (p > end || n > (size_t)(end - p)) quit(FULL);
    next = p + n;
    if (next > fresh) fresh = next;
    return p;
}
static void *take(size_t n, size_t edge) {
    long list = -1;                                       // one with an edge of its own stays where it is
    if (n > (size_t)1 << 40) quit(FULL);
    if (edge <= 16) {
        n = rounded(n, &list);
        Free *f = lists[list];
        if (f) { lists[list] = f->next; return f; }
    }
    void *p = cut((n + 15) & ~(size_t)15, edge < 16 ? 16 : edge);
    ((Head *)p)[-1] = (Head){ n, list };
    return p;
}
static int is_last(const Head *h) { return h->size >= LARGE && (uint8_t *)(h + 1) + h->size == next; }

// Clears what of a new block was used before.
static void *cleared(uint8_t *p, size_t n, const uint8_t *old) {
    if (p < old) memset(p, 0, n < (size_t)(old - p) ? n : (size_t)(old - p));
    return p;
}

void *malloc(size_t n) { return take(n, 16); }
void *calloc(size_t many, size_t of) {
    size_t n;
    if (__builtin_mul_overflow(many, of, &n)) quit(FULL);
    const uint8_t *old = fresh;
    return cleared(take(n, 16), n, old);
}
void free(void *p) {
    if (!p) return;
    Head *h = (Head *)p - 1;
    if (h->list < 0) return;
    if (is_last(h)) { next = (uint8_t *)h; return; }
    Free *f = p;
    f->next = lists[h->list];
    lists[h->list] = f;
}
void *realloc(void *p, size_t n) {
    if (!p) return malloc(n);
    Head *h = (Head *)p - 1;
    const size_t had = h->size;
    if (n <= had) return p;
    if (h->list >= 0 && is_last(h)) {                     // it grows in its place
        long list;
        const size_t all = rounded(n, &list);
        if (all > (size_t)(end - (uint8_t *)p)) quit(FULL);
        *h = (Head){ all, list };
        next = (uint8_t *)p + all;
        if (next > fresh) fresh = next;
        return p;
    }
    void *q = malloc(n);
    memcpy(q, p, had);
    free(p);
    return q;
}
int posix_memalign(void **p, size_t edge, size_t n) { *p = take(n, edge); return 0; }

static int err;
int *__errno_location(void) { return &err; }
// Blood's runtime takes whole slabs this way and keeps them.
void *mmap(void *at, size_t n, int how, int what, int fd, long from) {
    (void)at; (void)how; (void)what; (void)from;
    if (fd >= 0) { err = ENOSYS; return (void *)-1; }
    const uint8_t *old = fresh;
    return cleared(cut(n, 65536), n, old);
}
int munmap(void *p, size_t n) { (void)p; (void)n; return 0; }
int madvise(void *p, size_t n, int what) { (void)p; (void)n; (void)what; return 0; }
int mprotect(void *p, size_t n, int how) { (void)p; (void)n; (void)how; return 0; }

// ---------------------------------------------------------------- everything else

_Noreturn void _exit(int code) { quit(code); }
// Blood jumps back to where it was called when it finds a mistake. Here that is the end.
int _setjmp(void **at) { (void)at; return 0; }
_Noreturn void _longjmp(void **at, int v) { (void)at; (void)v; quit(TRAP); }

int atexit(void (*f)(void)) { (void)f; return 0; }
static void *of_thread[64];
static unsigned keys;
int pthread_key_create(unsigned *key, void (*gone)(void *)) { (void)gone; *key = keys++; return keys > 64 ? ENOMEM : 0; }
int pthread_setspecific(unsigned key, const void *v) { of_thread[key & 63] = (void *)v; return 0; }
int pthread_atfork(void (*a)(void), void (*b)(void), void (*c)(void)) { (void)a; (void)b; (void)c; return 0; }
uintptr_t pthread_self(void) { return 1; }
int sched_yield(void) { return 0; }
int nanosleep(const void *want, void *left) { (void)want; (void)left; return 0; }          // for a lock, which is never held here
int getpid(void) { return 1; }
int getppid(void) { return 1; }
int getpagesize(void) { return 16384; }
unsigned long getauxval(unsigned long what) { return what == 6 ? 16384 : 0; }
static char *no_environment[1];
char **environ = no_environment;
void *dlsym(void *in, const char *name) { (void)in; (void)name; return NULL; }
char *dlerror(void) { return NULL; }
long write(int fd, const void *b, size_t n) { (void)fd; (void)b; return (long)n; }     // what a trap has to say
int snprintf(char *b, size_t n, const char *f, ...) { (void)f; if (n) b[0] = 0; return 0; }
#define NONE(name) long name(void) { err = ENOSYS; return -1; }
NONE(close) NONE(fcntl) NONE(fstat) NONE(open) NONE(read) NONE(syscall) NONE(dprintf)

// ---------------------------------------------------------------- the door

// door.blood
void plug_door(const uint8_t *name, size_t name_n, const uint8_t *in, size_t n);
void plug_say(uint8_t kind, const uint8_t *b, size_t n) { begin->say(begin, kind, b, n); }

__attribute__((visibility("default"))) void yobu_image(const struct begin *d, const uint8_t *in, size_t name, size_t n) {
    if (!begin) {
        next = fresh = d->room;
        end = next + d->size;
    }
    begin = d;
    plug_door(in, name, in + name, n);
}
