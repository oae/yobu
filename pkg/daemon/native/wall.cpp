// Plugins on Windows, seen from the daemon: it makes the process that pkg/plug/native/windows.c is, looks from outside whether its wall
// is up, gives it the question and takes the answer. Nothing that a plugin wrote is taken apart here.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <userenv.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../plug/native/wall.h"

typedef unsigned char u8;
typedef unsigned long long u64;
extern "C" { long long yobu_send(int fd, const char *b, u64 n); int yobu_shut(int fd); }

namespace {
enum { FINE = 0, SILENT = 1, NO_WALL = 9 };
/// What is to be run. The daemon runs one at a time.
struct Work { wchar_t *program; u8 *question; u64 name, text, room, code, data; HANDLE image; int out; };
/// A process that has not been given anything yet.
struct Place { HANDLE job, process, bell; plug_talk *talk; };
Work *work; HANDLE begun, ended, now_running; volatile LONG end_code = -1, stopped; SRWLOCK lock = SRWLOCK_INIT;
/// So long one waits for the next question before it goes, in milliseconds. While a person searches there is one after each letter.
const DWORD PATIENCE = 20000;

/// Whether these bytes have an instruction in them that asks Windows for something, wherever one may begin to read them: `syscall`,
/// `sysenter`, `int 2e`, and `int 2d`, which writes to whoever listens to the kernel. What they mean to who wrote them does not matter.
bool asks(const u8 *b, u64 n) { for (u64 i = 0; i + 1 < n; i++) if ((b[i] == 0x0f && (b[i + 1] == 0x05 || b[i + 1] == 0x34)) || (b[i] == 0xcd && (b[i + 1] == 0x2d || b[i + 1] == 0x2e))) return true; return false; }

HANDLE piece(u64 n, DWORD how) { return CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, how, (DWORD)(n >> 32), (DWORD)n, nullptr); }
/// The same piece of memory for the plugin's process, which can do no more with it than `rights` says.
HANDLE handed(HANDLE h, DWORD rights) { HANDLE t = nullptr; DuplicateHandle(GetCurrentProcess(), h, GetCurrentProcess(), &t, rights, TRUE, 0); return t; }

HANDLE new_job() {
    HANDLE j = CreateJobObjectW(nullptr, nullptr); if (!j) return nullptr;
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION l = {};
    l.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION | JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_JOB_TIME;
    l.BasicLimitInformation.ActiveProcessLimit = 1; l.BasicLimitInformation.PerJobUserTimeLimit.QuadPart = 20000000; l.JobMemoryLimit = 200u << 20;
    JOBOBJECT_BASIC_UI_RESTRICTIONS u = { 0xff };
    if (SetInformationJobObject(j, JobObjectExtendedLimitInformation, &l, sizeof l) && SetInformationJobObject(j, JobObjectBasicUIRestrictions, &u, sizeof u)) return j;
    CloseHandle(j); return nullptr;
}

void leave(Place &p) {
    if (p.job) { TerminateJobObject(p.job, 1); CloseHandle(p.job); }
    if (p.process) CloseHandle(p.process);
    if (p.bell) CloseHandle(p.bell);
    if (p.talk) UnmapViewOfFile(p.talk);
    p = {};
}
/// The process, in the job from its first moment, as an app without any capability: no network, no file of the person's, no window.
bool born(Place &to, wchar_t *program) {
    // Windows wants to have heard of the app before. It stays known until Yobu is uninstalled (pkg/shelf/native/home.cpp).
    PSID sid = nullptr; HRESULT known = CreateAppContainerProfile(L"Yobu.Plugin", L"Yobu plugin", L"What a plugin of Yobu may do: nothing", nullptr, 0, &sid);
    if (known == HRESULT_FROM_WIN32(ERROR_ALREADY_EXISTS)) known = DeriveAppContainerSidFromAppContainerName(L"Yobu.Plugin", &sid);
    if (FAILED(known)) return false;
    SECURITY_CAPABILITIES none = { sid, nullptr, 0, 0 };
    HANDLE talk = piece(PLUG_TALK, PAGE_READWRITE); to.job = new_job(); to.bell = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    to.talk = talk ? (plug_talk *)MapViewOfFile(talk, FILE_MAP_WRITE, 0, 0, 0) : nullptr; HANDLE j = to.job;
    HANDLE give[2] = { talk ? handed(talk, SECTION_MAP_READ | SECTION_MAP_WRITE | SECTION_QUERY) : nullptr, to.bell ? handed(to.bell, SYNCHRONIZE) : nullptr };
    if (talk) CloseHandle(talk);
    DWORD64 firm[2] = { PROCESS_CREATION_MITIGATION_POLICY_DEP_ENABLE | PROCESS_CREATION_MITIGATION_POLICY_SEHOP_ENABLE | PROCESS_CREATION_MITIGATION_POLICY_FORCE_RELOCATE_IMAGES_ALWAYS_ON
        | PROCESS_CREATION_MITIGATION_POLICY_HEAP_TERMINATE_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_BOTTOM_UP_ASLR_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_HIGH_ENTROPY_ASLR_ALWAYS_ON
        | PROCESS_CREATION_MITIGATION_POLICY_STRICT_HANDLE_CHECKS_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_WIN32K_SYSTEM_CALL_DISABLE_ALWAYS_ON
        | PROCESS_CREATION_MITIGATION_POLICY_EXTENSION_POINT_DISABLE_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_BLOCK_NON_MICROSOFT_BINARIES_ALWAYS_ON
        | PROCESS_CREATION_MITIGATION_POLICY_FONT_DISABLE_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_IMAGE_LOAD_NO_REMOTE_ALWAYS_ON | PROCESS_CREATION_MITIGATION_POLICY_IMAGE_LOAD_NO_LOW_LABEL_ALWAYS_ON
        | PROCESS_CREATION_MITIGATION_POLICY_IMAGE_LOAD_PREFER_SYSTEM32_ALWAYS_ON, 0 };
    DWORD childless = PROCESS_CREATION_CHILD_PROCESS_RESTRICTED;
    STARTUPINFOEXW s = {}; s.StartupInfo.cb = sizeof s; PROCESS_INFORMATION p = {}; SIZE_T need = 0;
    InitializeProcThreadAttributeList(nullptr, 5, 0, &need); s.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)malloc(need);
    bool ok = j && to.talk && give[0] && give[1] && s.lpAttributeList && InitializeProcThreadAttributeList(s.lpAttributeList, 5, 0, &need);
    if (ok) {
        ok = UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, give, sizeof give, nullptr, nullptr)
            && UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES, &none, sizeof none, nullptr, nullptr)
            && UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_MITIGATION_POLICY, firm, sizeof firm[0], nullptr, nullptr)
            && UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY, &childless, sizeof childless, nullptr, nullptr)
            && UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &j, sizeof j, nullptr, nullptr);
        wchar_t line[80], system[MAX_PATH]; swprintf(line, 80, L"yobu-plug %llu %llu", (u64)give[0], (u64)give[1]); GetSystemDirectoryW(system, MAX_PATH);
        wchar_t empty[] = L"LOCALAPPDATA=C:\\\0";        // for an app Windows asks for this one, and it need not be true
        ok = ok && CreateProcessW(program, line, nullptr, nullptr, TRUE, CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT, empty, system, &s.StartupInfo, &p);
        DeleteProcThreadAttributeList(s.lpAttributeList);
    }
    free(s.lpAttributeList); FreeSid(sid); for (HANDLE h : give) if (h) CloseHandle(h);
    if (ok) { CloseHandle(p.hThread); to.process = p.hProcess; } else leave(to);
    return ok;
}

/// Whether the plugin's process has nothing left that can be run but its own code, which begins with `asks` being false, and the one page
/// of ours, of which the same is so.
bool walled(HANDLE p, const Work &w) {
    MEMORY_BASIC_INFORMATION m; int run = 0; u64 own = 0; static u8 page[4096];
    for (u8 *at = nullptr; VirtualQueryEx(p, at, &m, sizeof m); at = (u8 *)m.BaseAddress + m.RegionSize) {
        if (m.State != MEM_COMMIT || m.Protect == PAGE_NOACCESS) continue;
        if (!(m.Protect & (PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY))) continue;
        if (m.Protect != PAGE_EXECUTE_READ) return false;
        SIZE_T got = 0;
        if (m.Type == MEM_IMAGE) { if (own++ || m.RegionSize != sizeof page || !ReadProcessMemory(p, m.BaseAddress, page, sizeof page, &got) || got != sizeof page || asks(page, sizeof page)) return false; }
        else if (m.Type != MEM_MAPPED || run++ || m.RegionSize != w.data - w.code || (u64)((u8 *)m.BaseAddress - (u8 *)m.AllocationBase) != PLUG_PAGE + w.code) return false;
    }
    return run == 1 && own == 1;
}

/// Waits until it is so far, no longer than `most` milliseconds. It takes a moment that is much shorter than what Windows calls one.
bool comes(HANDLE p, const plug_talk *t, LONG state, double most) {
    LARGE_INTEGER from, now, f; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&from);
    HANDLE clock = CreateWaitableTimerExW(nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS); bool so = false;
    for (;;) {
        LONG at = (LONG)t->state; MemoryBarrier();
        if (at >= state) { so = at == state || (state == PLUG_SAID && at == PLUG_FAILED); break; }
        if (WaitForSingleObject(p, 0) != WAIT_TIMEOUT) break;
        QueryPerformanceCounter(&now); double ms = (now.QuadPart - from.QuadPart) * 1000.0 / f.QuadPart;
        if (ms > most) break;
        LARGE_INTEGER nap; nap.QuadPart = -(ms < 5 ? 1000 : 5000);
        if (clock && SetWaitableTimer(clock, &nap, 0, nullptr, nullptr, FALSE)) WaitForSingleObject(clock, 50); else Sleep(1);
    }
    if (clock) CloseHandle(clock);
    return so;
}

/// Asks it, and answers how that ended. Why there was no wall stands above the first four bits, for whoever looks for that: the image was not
/// handed over, it did not come in time, it left by itself (with its own reason above that), or something could still be run there.
LONG ask(Place &p, const Work &w) {
    plug_talk *t = p.talk; HANDLE given = nullptr;
    if (!DuplicateHandle(GetCurrentProcess(), w.image, p.process, &given, SECTION_MAP_READ | SECTION_MAP_EXECUTE | SECTION_QUERY, FALSE, 0)) return NO_WALL + 16;
    t->handle = (u64)given; t->image = (unsigned)w.room; SetEvent(p.bell);
    // A program that Windows has never seen is held back at its first start until the virus scanner has an opinion, which can take longer than
    // anything else here. How long the person waits is for the daemon to say: it ends the job.
    if (!comes(p.process, t, PLUG_WALLED, 30000)) { DWORD left = 0; GetExitCodeProcess(p.process, &left); return left == STILL_ACTIVE ? NO_WALL + 32 : NO_WALL + 48 + (LONG)((left & 0xfff) << 8); }
    if (!walled(p.process, w)) return NO_WALL + 64;
    memcpy((u8 *)t + 4096, w.question, w.name + w.text); t->name = (unsigned)w.name; t->text = (unsigned)w.text;
    MemoryBarrier(); t->state = PLUG_GO;
    const bool said = comes(p.process, t, PLUG_SAID, 3000);
    // Nobody can change what is there once the process is gone.
    TerminateJobObject(p.job, 1);
    if (WaitForSingleObject(p.process, 5000) != WAIT_OBJECT_0 || !said || t->state != PLUG_SAID || t->kind > 255 || t->n > PLUG_ANSWER_MOST + 1) {
        yobu_send(w.out, "W", 1);                           // the wall was up, and no answer came
        return SILENT;
    }
    const unsigned n = t->n + 1; const u8 head[6] = { 'W', (u8)n, (u8)(n >> 8), (u8)(n >> 16), (u8)(n >> 24), (u8)t->kind };
    const char *b = (const char *)t + PLUG_ANSWER; u64 all = t->n > PLUG_ANSWER_MOST ? 0 : t->n;
    for (u64 at = 0; at < sizeof head;) { long long k = yobu_send(w.out, (const char *)head + at, sizeof head - at); if (k <= 0) return SILENT; at += k; }
    for (u64 at = 0; at < all;) { long long k = yobu_send(w.out, b + at, all - at); if (k <= 0) return SILENT; at += k; }
    return FINE;
}

DWORD WINAPI serve(void *) {
    Place next = {};
    for (;;) {
        if (WaitForSingleObject(begun, next.process ? PATIENCE : INFINITE) != WAIT_OBJECT_0) { leave(next); continue; }
        Work *w = (Work *)InterlockedExchangePointer((void **)&work, nullptr); if (!w) continue;
        LONG code = NO_WALL;
        if ((next.process && WaitForSingleObject(next.process, 0) == WAIT_TIMEOUT) || (leave(next), born(next, w->program))) {
            AcquireSRWLockExclusive(&lock); now_running = next.job; ReleaseSRWLockExclusive(&lock);
            if (!stopped) code = ask(next, *w);
            AcquireSRWLockExclusive(&lock); now_running = nullptr; ReleaseSRWLockExclusive(&lock);
        }
        leave(next); end_code = code; SetEvent(ended); yobu_shut(w->out);
        if ((code & 15) != NO_WALL) born(next, w->program);
        CloseHandle(w->image); free(w->program); free(w->question); free(w);
    }
}
}

/// Runs an image once in a process of its own. `question`: `name` bytes that say what to do, then `text` bytes to do it with. The answer
/// comes to `out` as it does on Linux: `W`, a length, a kind, that many bytes. 1: it has begun, and `out` is not the caller's any more.
/// `n` is 0: the reader of a plugin.json, which is Yobu's own and stands behind the same wall.
extern "C" int yobu_wall_run(const char *program, u64 program_n, const u8 *image, u64 n, const u8 *question, u64 name, u64 text, int out) {
    static const u8 reader[] = {
#embed "reader.img"
    };
    if (!n) { image = reader; n = sizeof reader; }
    unsigned h[8]; if (n < PLUG_PAGE) return 0;
    memcpy(h, image, sizeof h); const u64 code = h[3], data = h[4], travels = h[5], memory = h[6];
    if (memcmp(h, "YPI2", 4) || memory > 16u << 20 || code >= data || data > travels || travels > memory || n != PLUG_PAGE + travels || asks(image + PLUG_PAGE + code, data - code)) return 0;
    if (name + text > PLUG_QUESTION_MOST) return 0;
    if (!ended) {
        ended = CreateEventW(nullptr, TRUE, FALSE, nullptr); begun = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        HANDLE t = CreateThread(nullptr, 0, serve, nullptr, 0, nullptr); if (!t) { CloseHandle(ended); ended = nullptr; return 0; }
        CloseHandle(t);
    }
    Work *w = (Work *)calloc(1, sizeof *w); if (!w) return 0;
    w->name = name; w->text = text; w->code = code; w->data = data; w->out = out; w->room = PLUG_PAGE + memory;
    w->program = (wchar_t *)calloc(program_n + 1, 2); w->question = (u8 *)malloc(name + text + 1); w->image = piece(w->room, PAGE_EXECUTE_READWRITE);
    void *to = w->image ? MapViewOfFile(w->image, FILE_MAP_WRITE, 0, 0, 0) : nullptr;
    if (w->program && w->question && to) {
        MultiByteToWideChar(CP_UTF8, 0, program, (int)program_n, w->program, (int)program_n); for (wchar_t *c = w->program; *c; c++) if (*c == '/') *c = '\\';
        memcpy(w->question, question, name + text); memcpy(to, image, n); UnmapViewOfFile(to);
        ResetEvent(ended); end_code = -1; stopped = 0; InterlockedExchangePointer((void **)&work, w); SetEvent(begun); return 1;
    }
    if (to) UnmapViewOfFile(to);
    if (w->image) CloseHandle(w->image);
    free(w->program); free(w->question); free(w); return 0;
}
/// Ends it at once.
extern "C" void yobu_wall_stop(void) { AcquireSRWLockShared(&lock); stopped = 1; if (now_running) TerminateJobObject(now_running, 1); ReleaseSRWLockShared(&lock); }
/// How it ended, -1 while it has not.
extern "C" int yobu_wall_end(void) { return ended && WaitForSingleObject(ended, 0) == WAIT_OBJECT_0 ? (int)end_code : -1; }
