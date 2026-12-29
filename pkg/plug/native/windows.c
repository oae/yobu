// yobu-plug.exe: one plugin, behind a wall, on Windows. Here is what happens before the first instruction of it runs.
//   yobu-plug TALK BELL               a piece of memory and an event of the daemon, as numbers of handles
// It is started before there is a plugin for it, because Windows takes long to start a program, and waits for the bell. Then it gets the
// image, does what is written here, and is gone after this one question.
//
// Windows has nothing like seccomp: whoever can execute the instruction `syscall` can ask the kernel for anything. So this process
// loses that instruction. The daemon runs no image that has one in it, at whatever byte (wall.cpp). When its turn comes, every library
// is gone, Windows' own too, and of this program one page is left, which has none either: from there on nothing in this process can ask
// for anything. It gets its question and gives its answer in the memory that it shares with the daemon, and the daemon ends it. The
// daemon looks from outside whether all this is so before it gives the question away.
// That it runs with the rights of an app container, without any capability, in a job of its own, is the second wall.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winternl.h>
#include <stddef.h>
#include "wall.h"

#define NO_WALL 9
#define SYSV __attribute__((sysv_abi))

// As `yobu plugin build` writes it (host.c has the same).
struct image { char magic[4]; uint32_t cpu, entry, code, data, travels, memory, places; uint32_t place[]; };

// Door 1, as last.h has it for Linux. An image is called the way Linux calls.
struct begin {
    uint8_t *room;
    size_t size;
    SYSV void (*say)(const struct begin *, uint32_t kind, const uint8_t *, size_t);
    SYSV void (*quit)(int);
};
typedef uint64_t __attribute__((aligned(1), may_alias)) word;
struct gone { void *at; size_t n; };
struct plan {
    struct begin begin;              // first, so that `say` finds the rest
    void *image;                     // its first instruction: `enter` takes it from here
    struct plug_talk *talk;
    uint32_t unmap, release, protect;                // the numbers that these calls have in this Windows
    uint32_t views, blocks, lids;                    // what goes: files and libraries, memory, pages of this program
    struct gone last;                                // this program up to its last page
    struct gone gone[512];
};
_Static_assert(offsetof(struct plan, image) == 32, "enter: takes it from there");

// The one library it needs comes from Windows' own folder.
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = { .Size = sizeof _load_config_used, .DependentLoadFlags = LOAD_LIBRARY_SEARCH_SYSTEM32 };

// ---------------------------------------------------------------- the last pages

// Pages of their own at the end of the program, in this order: `a` takes everything away and ends, on its last two bytes, with the call
// that takes `a` itself; the processor goes on with the first byte of `n`, which knows no way to ask for anything.
#define FIRST __attribute__((section(".last$b"), noinline))
#define LAST __attribute__((section(".last$o"), noinline))
extern const char first_page[], last_page[], last_end[];
_Noreturn SYSV void walled(struct plan *);
SYSV void enter(struct plan *, const uint8_t *in, size_t name, size_t n);
__asm__(".section .last$a, \"xr\"\n.balign 4096\n.globl first_page\nfirst_page:\n"
    // The last call: rbx is the plan, r12d its number, r13 the stack that it finds its fifth word on.
    ".section .last$m, \"xr\"\n.balign 4096\n.skip 4096 - 8, 0xcc\n.globl take_first\ntake_first:\n mov %r12d, %eax\n .byte 0x0f, 0x1f, 0x00\n syscall\n"
    ".section .last$n, \"xr\"\n.globl last_page\nlast_page:\n"
    " test %eax, %eax\n jnz 1f\n mov %rbx, %rdi\n mov %rbx, %rsp\n xor %ebp, %ebp\n call walled\n1: ud2\n"
    // The way into an image. It gets its four words and a stack, and every other register is empty, the vector ones too.
    ".balign 64\nempty: .skip 24\n .long 0x1f80\n .skip 548\n"
    ".globl enter\nenter:\n"
    ".irp r, rbx, rbp, r12, r13, r14, r15\n push %\\r\n .endr\n"
    " sub $8, %rsp\n mov %rdx, %r8\n mov $-1, %edx\n mov $~0x40200, %eax\n xrstor empty(%rip)\n mov %r8, %rdx\n"
    ".irp r, eax, ebx, ebp, r8d, r9d, r10d, r11d, r12d, r13d, r14d, r15d\n xor %\\r, %\\r\n .endr\n"
    " call *32(%rdi)\n add $8, %rsp\n"
    ".irp r, r15, r14, r13, r12, rbp, rbx\n pop %\\r\n .endr\n ret\n"
    ".section .last$z, \"xr\"\n.balign 4096, 0xcc\n.globl last_end\nlast_end:\n.text\n");
_Noreturn void take_first(void);

LAST static _Noreturn SYSV void over(struct plug_talk *t, uint32_t state) {
    __atomic_store_n(&t->state, state, __ATOMIC_RELEASE);
    for (;;) __builtin_ia32_pause();                 // the daemon ends it
}
LAST static SYSV void say(const struct begin *d, uint32_t kind, const uint8_t *b, size_t n) {
    struct plug_talk *t = ((const struct plan *)d)->talk;
    uint8_t *to = (uint8_t *)t + PLUG_ANSWER;
    const size_t most = n > PLUG_ANSWER_MOST ? PLUG_ANSWER_MOST + 1 : n;     // enough for the daemon to say what is wrong
    for (size_t i = 0; i < (n > PLUG_ANSWER_MOST ? 0 : n); i++) { to[i] = b[i]; __asm__ volatile("" ::: "memory"); }
    t->kind = kind; t->n = (uint32_t)most;
    over(t, PLUG_SAID);
}
// It has no way to the plan, and needs none: it ends as a crash does, for which nobody is left to write anything down.
LAST static SYSV void quit(int code) { (void)code; __asm__ volatile("xor %esp, %esp\n ud2"); __builtin_unreachable(); }
LAST _Noreturn SYSV void walled(struct plan *p) {
    struct plug_talk *t = p->talk;
    p->begin.say = say; p->begin.quit = quit;
    __atomic_store_n(&t->state, PLUG_WALLED, __ATOMIC_RELEASE);
    while (__atomic_load_n(&t->state, __ATOMIC_ACQUIRE) != PLUG_GO) __builtin_ia32_pause();
    enter(p, (const uint8_t *)t + 4096, t->name, t->text);
    over(t, PLUG_FAILED);
}

FIRST static long ask(uint32_t number, void *a, void *b, void *c, uint64_t d) {
    register uint64_t r10 __asm__("r10") = ~0ull, r8 __asm__("r8") = (uint64_t)b, r9 __asm__("r9") = (uint64_t)c;
    long r;
    // The fifth word stands above the room that a function leaves for the first four, and the way back.
    __asm__ volatile("sub $56, %%rsp\n mov %[d], 40(%%rsp)\n syscall\n add $56, %%rsp"
        : "=a"(r), "+r"(r10), "+r"(r8), "+r"(r9) : "a"(number), "d"(a), [d] "r"(d) : "rcx", "r11", "memory", "cc", "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5");
    return r;
}
FIRST _Noreturn static void take(struct plan *p) {
    struct gone *g = p->gone;
    for (uint32_t i = 0; i < p->lids; i++, g++) { void *at = g->at; size_t n = g->n; DWORD was; ask(p->protect, &at, &n, (void *)PAGE_NOACCESS, (uint64_t)&was); }
    for (uint32_t i = 0; i < p->views; i++, g++) ask(p->unmap, g->at, 0, 0, 0);
    for (uint32_t i = 0; i < p->blocks; i++, g++) { void *at = g->at; size_t n = 0; ask(p->release, &at, &n, (void *)MEM_RELEASE, 0); }
    // r9 is the new protection, and the fifth word where the old one goes.
    static_assert(offsetof(struct plan, last) % 8 == 0);
    __asm__ volatile("mov %[p], %%rbx\n mov %[n], %%r12d\n lea -128(%%rbx), %%rsp\n lea 64(%%rsp), %%rax\n mov %%rax, 40(%%rsp)\n"
        " mov $-1, %%r10\n lea %c[at](%%rbx), %%rdx\n lea %c[size](%%rbx), %%r8\n mov $1, %%r9d\n jmp take_first"
        :: [p] "r"(p), [n] "r"(p->protect), [at] "i"(offsetof(struct plan, last)), [size] "i"(offsetof(struct plan, last) + 8) : "memory", "rax", "rbx", "rdx", "r8", "r9", "r10", "r12");
    __builtin_unreachable();
}

// ---------------------------------------------------------------- before that

static _Noreturn void refuse(int step) { ExitProcess(NO_WALL + 16 * (UINT)step); }

// Reads `mov r10, rcx; mov eax, NUMBER` where Windows makes this call. Something else is there when another program has put itself in between.
static uint32_t number_of(HMODULE ntdll, const char *name) {
    const uint8_t *b = (const uint8_t *)(void *)GetProcAddress(ntdll, name);
    if (!b || b[0] != 0x4c || b[1] != 0x8b || b[2] != 0xd1 || b[3] != 0xb8 || b[6] || b[7]) refuse(1);
    return b[4] | (uint32_t)b[5] << 8;
}

// An image: what comes before its code can only be read, its code can never be written, its data never be run. The checks are those of host.c.
static void *lay(uint8_t *file, size_t room) {
    const struct image *h = (const void *)file;
    if (room < PLUG_PAGE || h->magic[0] != 'Y' || h->magic[1] != 'P' || h->magic[2] != 'I' || h->magic[3] != '2' || h->cpu != 62
        || h->memory > room - PLUG_PAGE || h->travels > h->memory || h->data > h->travels || h->code > h->data || h->entry < h->code || h->entry >= h->data
        || (h->code | h->data | h->memory) % PLUG_PAGE || h->places > (PLUG_PAGE - sizeof *h) / 4) refuse(2);
    uint8_t *to = file + PLUG_PAGE;
    for (uint32_t i = 0; i < h->places; i++) {
        if (h->place[i] < h->data || h->place[i] > h->memory - 8) refuse(3);
        *(word *)(to + h->place[i]) += (uint64_t)to;
    }
    const uint32_t entry = h->entry, code = h->code, data = h->data, memory = h->memory;
    DWORD was;
    if ((memory > data && !VirtualProtect(to + data, memory - data, PAGE_WRITECOPY, &was)) || !VirtualProtect(to + code, data - code, PAGE_EXECUTE_READ, &was)
        || !VirtualProtect(file, PLUG_PAGE + (size_t)code, PAGE_READONLY, &was)) refuse(4);
    return to + entry;
}

static void other_threads_go(HMODULE ntdll) {
    typedef LONG NTAPI next_thread(HANDLE, HANDLE, ACCESS_MASK, ULONG, ULONG, HANDLE *);
    next_thread *next = (next_thread *)(void *)GetProcAddress(ntdll, "NtGetNextThread");
    HANDLE at = NULL, t;
    if (!next) refuse(5);
    while (next(GetCurrentProcess(), at, THREAD_TERMINATE | THREAD_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, 0, 0, &t) >= 0) {
        if (GetThreadId(t) != GetCurrentThreadId() && (!TerminateThread(t, 0) || WaitForSingleObject(t, 1000))) refuse(6);
        if (at) CloseHandle(at);
        at = t;
    }
}

static HANDLE handle_of(const wchar_t **c) {
    uint64_t v = 0;
    while (**c && **c != ' ') ++*c;
    while (**c == ' ') ++*c;
    for (; **c >= '0' && **c <= '9'; ++*c) v = v * 10 + (uint64_t)(**c - '0');
    return (HANDLE)v;
}

_Noreturn void begin_here(void) {
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    const wchar_t *c = GetCommandLineW();
    HANDLE talk = handle_of(&c), bell = handle_of(&c);
    struct plug_talk *t = MapViewOfFile(talk, FILE_MAP_WRITE, 0, 0, 0);
    if (!t || !CloseHandle(talk)) refuse(7);

    uint8_t *hole = VirtualAlloc(NULL, (size_t)PLUG_HOLE + PLUG_STACK + PLUG_ROOM, MEM_RESERVE, PAGE_READWRITE);
    if (!hole || !VirtualAlloc(hole + PLUG_HOLE, (size_t)PLUG_STACK + PLUG_ROOM, MEM_COMMIT, PAGE_READWRITE)) refuse(8);
    uint8_t *top = hole + PLUG_HOLE + PLUG_STACK;
    struct plan *p = (struct plan *)(top - ((sizeof *p + 63) & ~63ull));
    p->begin.room = top; p->begin.size = PLUG_ROOM;
    p->talk = t;

    HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (!ntdll) refuse(9);
    p->unmap = number_of(ntdll, "NtUnmapViewOfSection");
    p->release = number_of(ntdll, "NtFreeVirtualMemory");
    p->protect = number_of(ntdll, "NtProtectVirtualMemory");

    if (WaitForSingleObject(bell, INFINITE) != WAIT_OBJECT_0) refuse(13);
    HANDLE image = (HANDLE)t->handle;
    uint8_t *file = MapViewOfFile(image, FILE_MAP_COPY | FILE_MAP_EXECUTE, 0, 0, 0);
    if (!file || !CloseHandle(image) || !CloseHandle(bell)) refuse(14);
    p->image = lay(file, t->image);
    other_threads_go(ntdll);
    PROCESS_MITIGATION_DYNAMIC_CODE_POLICY fixed = { .ProhibitDynamicCode = 1 };
    if (!SetProcessMitigationPolicy(ProcessDynamicCodePolicy, &fixed, sizeof fixed)) refuse(10);

    // Everything goes that is not the plugin's, or Windows' own note of this process and its thread, which it does not give back.
    uint8_t *me = (uint8_t *)GetModuleHandleW(NULL), *teb = (uint8_t *)NtCurrentTeb(), *peb = (uint8_t *)((TEB *)teb)->ProcessEnvironmentBlock;
    MEMORY_BASIC_INFORMATION m, notes, own;
    if (!VirtualQuery(teb, &notes, sizeof notes) || !VirtualQuery(peb, &own, sizeof own)) refuse(11);
    struct gone *g = p->gone, *end = p->gone + 512;
    for (const char *at = last_end; VirtualQuery(at, &m, sizeof m) && m.AllocationBase == me; at = (char *)m.BaseAddress + m.RegionSize) {
        if (g == end) refuse(12);
        *g++ = (struct gone){ m.BaseAddress, m.RegionSize }; p->lids++;
    }
    for (int blocks = 0; blocks < 2; blocks++) {
        for (uint8_t *at = NULL; VirtualQuery(at, &m, sizeof m); at = (uint8_t *)m.BaseAddress + m.RegionSize) {
            if (m.State == MEM_FREE || m.BaseAddress != m.AllocationBase || (m.Type == MEM_PRIVATE) != blocks) continue;
            const uint8_t *a = m.AllocationBase;
            if (a == me || a == file || a == (uint8_t *)t || a == hole || a == notes.AllocationBase || a == own.AllocationBase) continue;
            if (g == end) refuse(12);
            *g++ = (struct gone){ m.AllocationBase, 0 };
            if (blocks) p->blocks++; else p->views++;
        }
    }
    p->last = (struct gone){ me, (size_t)((uint8_t *)last_page - me) };
    // The way there needs a stack that stays.
    __asm__ volatile("mov %[p], %%rcx\n lea -4096(%%rcx), %%rsp\n and $-16, %%rsp\n call *%[take]\n ud2" :: [p] "r"(p), [take] "r"(take) : "rcx", "memory");
    __builtin_unreachable();
}
