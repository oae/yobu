// What Yobu's programs need of Windows to talk to each other and to be started, where Linux has a call of its own for it.
//
// Every end that a program can wait for is a socket here, because Windows can wait for several things of one kind only. They are
// sockets of this computer, on a file in a folder that only the person can open, and none of them is ever on a network. A number
// below zero is an error, with the numbers that Blood's own library uses.
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <afunix.h>
#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#ifndef SIO_AF_UNIX_GETPEERPID
#define SIO_AF_UNIX_GETPEERPID _WSAIOR(IOC_VENDOR, 256)
#endif
enum { AGAIN = -11, NO_ROOM = -12, NOT_ALLOWED = -13, GONE = -32, NOT_THERE = -2 };

static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static BOOL CALLBACK begin(PINIT_ONCE o, void *a, void **b) { (void)o; (void)a; (void)b; WSADATA d; return !WSAStartup(MAKEWORD(2, 2), &d); }
static int ready(void) { return InitOnceExecuteOnce(&once, begin, 0, 0); }
static int wrong(void) {
    int e = WSAGetLastError();
    switch (e) { case WSAEWOULDBLOCK: return AGAIN; case WSAECONNRESET: case WSAECONNABORTED: case WSAENOTCONN: case WSAESHUTDOWN: return GONE; case WSAECONNREFUSED: case ERROR_FILE_NOT_FOUND: case WSAENETUNREACH: return NOT_THERE; case WSAEACCES: return NOT_ALLOWED; case WSAENOBUFS: return NO_ROOM; }
    return -5;
}
// Without WSA_FLAG_OVERLAPPED: only such a one can be what a program reads and writes as its standard input and output.
static SOCKET fresh(void) { return WSASocketW(AF_UNIX, SOCK_STREAM, 0, 0, 0, WSA_FLAG_NO_HANDLE_INHERIT); }
static int place(struct sockaddr_un *a, const char *path, unsigned long long n) {
    memset(a, 0, sizeof *a); a->sun_family = AF_UNIX;
    if (n >= sizeof a->sun_path) return 0;
    memcpy(a->sun_path, path, n); return 1;
}
static wchar_t *wide(const char *s, int n) {
    int k = MultiByteToWideChar(CP_UTF8, 0, s, n, 0, 0); wchar_t *w = malloc((k + 1) * sizeof *w); if (!w) return 0;
    MultiByteToWideChar(CP_UTF8, 0, s, n, w, k); w[k] = 0; return w;
}

/// The build of Windows: 22000 and later call themselves 11. What the usual call says is made up for programs without a manifest.
int yobu_windows(void) {
    OSVERSIONINFOW v = { sizeof v }; LONG (WINAPI *ask)(OSVERSIONINFOW *) = (void *)GetProcAddress(GetModuleHandleW(L"ntdll"), "RtlGetVersion");
    return ask && !ask(&v) ? (int)v.dwBuildNumber : 0;
}

int yobu_shut(int fd) { return closesocket((SOCKET)fd) ? wrong() : 0; }

/// The number of the program at the other end.
static DWORD peer(SOCKET s) { DWORD pid = 0, got = 0; return WSAIoctl(s, SIO_AF_UNIX_GETPEERPID, 0, 0, &pid, sizeof pid, &got, 0, 0) ? 0 : pid; }
static int user_of(HANDLE process, BYTE *room, DWORD size) {
    HANDLE t; DWORD got; if (!OpenProcessToken(process, TOKEN_QUERY, &t)) return 0;
    int ok = GetTokenInformation(t, TokenUser, room, size, &got); CloseHandle(t); return ok;
}
/// 1 when the program at the other end is one of the same person.
int yobu_peer_is_mine(int fd) {
    if (!ready()) return 0;
    DWORD pid = peer((SOCKET)fd); if (!pid) return 0;
    if (pid == GetCurrentProcessId()) return 1;
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid); if (!p) return 0;
    _Alignas(8) BYTE a[256], b[256]; int same = user_of(p, a, sizeof a) && user_of(GetCurrentProcess(), b, sizeof b) && EqualSid(((TOKEN_USER *)a)->User.Sid, ((TOKEN_USER *)b)->User.Sid);
    CloseHandle(p); return same;
}

/// Two ends that belong together. The file that they met on is gone again before this returns.
int yobu_pair(int *ends) {
    static volatile LONG count; struct sockaddr_un a; wchar_t dir[260]; char path[600];
    ends[0] = ends[1] = -1;
    if (!ready()) return -5;
    DWORD n = GetTempPathW(260, dir); if (!n || n >= 260) return -5;
    LARGE_INTEGER t; QueryPerformanceCounter(&t);
    int k = WideCharToMultiByte(CP_UTF8, 0, dir, n, path, 500, 0, 0); if (!k) return -5;
    const char *digits = "0123456789abcdef"; unsigned long long id = (unsigned long long)t.QuadPart * 1000003u + GetCurrentProcessId() * 4099ull + InterlockedIncrement(&count);
    path[k++] = 'y'; for (int i = 0; i < 16; i++) { path[k++] = digits[id & 15]; id >>= 4; } path[k] = 0;
    if (!place(&a, path, k)) return -36;
    SOCKET door = fresh(), one = fresh(), two = INVALID_SOCKET; int e = 0;
    if (door == INVALID_SOCKET || one == INVALID_SOCKET || bind(door, (void *)&a, sizeof a) || listen(door, 1) || connect(one, (void *)&a, sizeof a) || (two = accept(door, 0, 0)) == INVALID_SOCKET) e = wrong();
    // Nobody else can have come first.
    else if (peer(two) != GetCurrentProcessId()) e = NOT_ALLOWED;
    closesocket(door); wchar_t *w = wide(path, k); if (w) { DeleteFileW(w); free(w); }
    if (e) { closesocket(one); closesocket(two); return e; }
    SetHandleInformation((HANDLE)two, HANDLE_FLAG_INHERIT, 0);
    ends[0] = (int)one; ends[1] = (int)two; return 0;
}
int yobu_dial(const char *path, unsigned long long n) {
    struct sockaddr_un a; if (!ready() || !place(&a, path, n)) return -36;
    SOCKET s = fresh(); if (s == INVALID_SOCKET) return wrong();
    if (connect(s, (void *)&a, sizeof a)) { int e = wrong(); closesocket(s); return e; }
    return (int)s;
}
/// Waits for others on a file. One that is left over there from a program that has ended is taken away.
int yobu_listen(const char *path, unsigned long long n, int many) {
    struct sockaddr_un a; if (!ready() || !place(&a, path, n)) return -36;
    SOCKET s = fresh(); if (s == INVALID_SOCKET) return wrong();
    if (bind(s, (void *)&a, sizeof a) || listen(s, many)) { int e = WSAGetLastError() == WSAEADDRINUSE ? -98 : wrong(); closesocket(s); return e; }
    return (int)s;
}
int yobu_accept(int fd) { SOCKET s = accept((SOCKET)fd, 0, 0); if (s == INVALID_SOCKET) return wrong(); SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0); return (int)s; }
/// Another number for the same end, with a life of its own.
int yobu_twin(int fd) {
    WSAPROTOCOL_INFOW i; if (WSADuplicateSocketW((SOCKET)fd, GetCurrentProcessId(), &i)) return wrong();
    SOCKET s = WSASocketW(FROM_PROTOCOL_INFO, FROM_PROTOCOL_INFO, FROM_PROTOCOL_INFO, &i, 0, WSA_FLAG_NO_HANDLE_INHERIT); return s == INVALID_SOCKET ? wrong() : (int)s;
}
int yobu_never_wait(int fd) { u_long on = 1; return ioctlsocket((SOCKET)fd, FIONBIO, &on) ? wrong() : 0; }
long long yobu_send(int fd, const char *b, unsigned long long n) { int k = send((SOCKET)fd, b, n > 1 << 20 ? 1 << 20 : (int)n, 0); return k < 0 ? wrong() : k; }
/// `now`: does not wait for anything to come.
long long yobu_recv(int fd, char *b, unsigned long long n, int now) {
    if (now) { WSAPOLLFD p = { (SOCKET)fd, POLLRDNORM, 0 }; int k = WSAPoll(&p, 1, 0); if (!k) return AGAIN; if (k < 0) return wrong(); }
    int k = recv((SOCKET)fd, b, n > 1 << 20 ? 1 << 20 : (int)n, 0); if (k >= 0) return k;
    // The other program has ended. That is the end of what it says, however it went.
    k = wrong(); return k == GONE ? 0 : k;
}
struct one { int fd; short events, revents; };
/// Waits until something can be read of one of them. A number below zero is none.
int yobu_wait(struct one *all, unsigned long long n, int ms) {
    // More than the daemon ever has: `MAX_PEERS`, `PUSHES` and what it has itself.
    WSAPOLLFD p[256]; int at[256], k = 0;
    for (unsigned long long i = 0; i < n; i++) { all[i].revents = 0; if (all[i].fd >= 0 && k < 256) { p[k].fd = (SOCKET)all[i].fd; p[k].events = all[i].events & 4 ? POLLWRNORM : POLLRDNORM; p[k].revents = 0; at[k++] = (int)i; } }
    if (!k) { Sleep(ms < 0 ? INFINITE : ms); return 0; }
    int r = WSAPoll(p, k, ms); if (r < 0) return wrong();
    for (int i = 0; i < k; i++) all[at[i]].revents = p[i].revents ? 1 : 0;
    return r;
}

/// The end that this program was given as its standard input, which it does not hand on. -1: there is none.
int yobu_given(void) {
    HANDLE h = GetStdHandle(STD_INPUT_HANDLE); int kind = 0, size = sizeof kind;
    if (!ready() || !h || h == INVALID_HANDLE_VALUE || getsockopt((SOCKET)h, SOL_SOCKET, SO_TYPE, (char *)&kind, &size)) return -1;
    SetHandleInformation(h, HANDLE_FLAG_INHERIT, 0); SetStdHandle(STD_INPUT_HANDLE, 0); SetStdHandle(STD_OUTPUT_HANDLE, 0);
    return (int)(SOCKET)h;
}

// ---------------------------------------------------------------------------------------------------------------- memory

static void *volatile room_at;
/// Room for `len` bytes, of which none takes memory yet.
void *yobu_room(unsigned long long len) { void *p = VirtualAlloc(0, len, MEM_RESERVE, PAGE_READWRITE); room_at = p; return p; }
/// The newest room.
void *yobu_room_at(void) { return room_at; }
int yobu_room_use(void *at, unsigned long long len) { return VirtualAlloc(at, len, MEM_COMMIT, PAGE_READWRITE) ? 0 : NO_ROOM; }
int yobu_room_clear(void *at, unsigned long long len) { return !len || VirtualFree(at, len, MEM_DECOMMIT) ? 0 : -5; }

// ---------------------------------------------------------------------------------------------------------------- programs

/// `words`: each with a zero behind it. `end`: what the program reads and writes, or -1 for nothing. Answers its handle.
int yobu_start(const char *words, unsigned long long size, int end) {
    size_t cap = size * 2 + 64, n = 0; char *line = malloc(cap * 2); if (!line) return NO_ROOM;
    // As every Windows program takes its command line apart: a backslash counts only before a quotation mark.
    for (const char *w = words; w < words + size; w += strlen(w) + 1) {
        if (n) line[n++] = ' ';
        line[n++] = '"'; int back = 0;
        for (const char *c = w; *c; c++) {
            if (*c == '"') { while (back--) line[n++] = '\\'; line[n++] = '\\'; back = 0; } else back = *c == '\\' ? back + 1 : 0;
            line[n++] = *c;
        }
        while (back--) line[n++] = '\\';
        line[n++] = '"';
    }
    line[n] = 0;
    wchar_t *file = wide(words, -1), *all = wide(line, -1); free(line);
    if (file) for (wchar_t *c = file; *c; c++) if (*c == '/') *c = '\\';
    STARTUPINFOEXW s = { 0 }; PROCESS_INFORMATION p = { 0 }; HANDLE give[2]; int many = 0, ok = 0;
    s.StartupInfo.cb = sizeof s; s.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    SECURITY_ATTRIBUTES sa = { sizeof sa, 0, TRUE };
    HANDLE none = CreateFileW(L"NUL", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, 0), mine = none;
    if (end >= 0) { mine = (HANDLE)(SOCKET)end; SetHandleInformation(mine, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT); give[many++] = mine; }
    give[many++] = none;
    s.StartupInfo.hStdInput = s.StartupInfo.hStdOutput = mine; s.StartupInfo.hStdError = none;
    // It gets these handles and no others.
    SIZE_T need = 0; InitializeProcThreadAttributeList(0, 1, 0, &need); s.lpAttributeList = malloc(need);
    if (file && all && s.lpAttributeList && InitializeProcThreadAttributeList(s.lpAttributeList, 1, 0, &need)) {
        if (UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, give, many * sizeof *give, 0, 0))
            ok = CreateProcessW(file, all, 0, 0, TRUE, CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT, 0, 0, &s.StartupInfo, &p);
        DeleteProcThreadAttributeList(s.lpAttributeList);
    }
    int e = ok ? 0 : GetLastError() == ERROR_FILE_NOT_FOUND ? NOT_THERE : -5;
    if (end >= 0) SetHandleInformation(mine, HANDLE_FLAG_INHERIT, 0);
    free(s.lpAttributeList); free(file); free(all); CloseHandle(none);
    if (!ok) return e;
    // Whatever this one shows may come to the front, as what the person asked for.
    AllowSetForegroundWindow(p.dwProcessId);
    CloseHandle(p.hThread); return (int)(INT_PTR)p.hProcess;
}
/// Lets go of a program that was started, and ends it before when `now`.
void yobu_leave(int process, int now) { HANDLE h = (HANDLE)(INT_PTR)process; if (now) TerminateProcess(h, 1); CloseHandle(h); }
/// 1 when it has ended.
int yobu_ended(int process) { return WaitForSingleObject((HANDLE)(INT_PTR)process, 0) == WAIT_OBJECT_0; }

/// The icon of this program in the size of the title bar and the icons beside the clock, or in that of the taskbar.
static BOOL CALLBACK first_icon(HMODULE m, LPCWSTR kind, LPWSTR name, LONG_PTR to) { int *t = (int *)to; (void)kind; *(HICON *)(t + 2) = LoadImageW(m, name, IMAGE_ICON, t[0], t[1], 0); return FALSE; }
void *yobu_icon(int little) {
    struct { int w, h; HICON it; } f = { GetSystemMetrics(little ? SM_CXSMICON : SM_CXICON), GetSystemMetrics(little ? SM_CYSMICON : SM_CYICON), 0 };
    EnumResourceNamesW(GetModuleHandleW(0), (LPCWSTR)RT_GROUP_ICON, first_icon, (LONG_PTR)&f);
    return f.it ? f.it : LoadIconW(0, (LPCWSTR)IDI_APPLICATION);
}
/// Ends it. `yobu_leave` still has to let go of it.
void yobu_kill(int process) { TerminateProcess((HANDLE)(INT_PTR)process, 1); }
/// Lets it take the front of the screen, for what the person has just asked this program.
void yobu_let_front(int process) { DWORD id = GetProcessId((HANDLE)(INT_PTR)process); if (id) AllowSetForegroundWindow(id); }

// ---------------------------------------------------------------------------------------------------------------- folders

struct watch { int out; HANDLE change, wait; wchar_t *dir; struct watch *next; };
static struct watch *watches; static SRWLOCK watching = SRWLOCK_INIT;
static void CALLBACK changed(void *p, BOOLEAN late) { struct watch *w = p; (void)late; send((SOCKET)w->out, "", 1, 0); FindNextChangeNotification(w->change); }
/// Says a byte on `out` whenever something in the folder is written, comes or goes. A folder that is not there is left out, and
/// so is one that leads to another when it has to be one `itself`.
void yobu_watch(int out, const char *dir, unsigned long long n, int itself) {
    wchar_t *d = wide(dir, (int)n); if (!d) return;
    if (itself && GetFileAttributesW(d) & FILE_ATTRIBUTE_REPARSE_POINT) { free(d); return; }
    AcquireSRWLockExclusive(&watching);
    struct watch *w = watches; while (w && (w->out != out || wcscmp(w->dir, d))) w = w->next;
    if (w || !(w = calloc(1, sizeof *w))) { free(d); ReleaseSRWLockExclusive(&watching); return; }
    w->out = out; w->dir = d;
    w->change = FindFirstChangeNotificationW(d, FALSE, FILE_NOTIFY_CHANGE_FILE_NAME | FILE_NOTIFY_CHANGE_DIR_NAME | FILE_NOTIFY_CHANGE_LAST_WRITE | FILE_NOTIFY_CHANGE_SIZE);
    if (w->change == INVALID_HANDLE_VALUE || !RegisterWaitForSingleObject(&w->wait, w->change, changed, w, INFINITE, WT_EXECUTEDEFAULT)) { free(d); free(w); } else { w->next = watches; watches = w; }
    ReleaseSRWLockExclusive(&watching);
}
void yobu_unwatch(int out) {
    AcquireSRWLockExclusive(&watching);
    for (struct watch **at = &watches; *at;) {
        struct watch *w = *at; if (w->out != out) { at = &w->next; continue; }
        *at = w->next; UnregisterWaitEx(w->wait, INVALID_HANDLE_VALUE); FindCloseChangeNotification(w->change); free(w->dir); free(w);
    }
    ReleaseSRWLockExclusive(&watching);
}

// ---------------------------------------------------------------------------------------------------------------- files

/// What `path` is: 1 a file, whose first bytes are put into `head`, 2 a folder. 0 for a link, for what is on another computer, and for
/// a file that would first have to be brought from one.
int yobu_look(const char *path, unsigned long long n, unsigned char *head, unsigned long long room) {
    wchar_t *w = wide(path, (int)n), real[1024]; if (!w) return 0;
    for (wchar_t *c = w; *c; c++) if (*c == '/') *c = '\\';
    // Only `C:\...`: a name such as `\\server\folder` would already greet that computer when it is opened.
    int ok = ((w[0] | 32) >= 'a' && (w[0] | 32) <= 'z') && w[1] == ':' && w[2] == '\\';
    if (ok) { wchar_t root[] = { w[0], ':', '\\', 0 }; UINT d = GetDriveTypeW(root); ok = d == DRIVE_FIXED || d == DRIVE_REMOVABLE || d == DRIVE_CDROM || d == DRIVE_RAMDISK; }
    HANDLE f = ok ? CreateFileW(w, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, 0, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_OPEN_NO_RECALL, 0) : INVALID_HANDLE_VALUE;
    free(w);
    if (f == INVALID_HANDLE_VALUE) return 0;
    BY_HANDLE_FILE_INFORMATION i; int kind = 0; memset(head, 0, room);
    // A folder on the way may have been a link to another computer.
    DWORD k = GetFinalPathNameByHandleW(f, real, 1024, VOLUME_NAME_DOS);
    if (k && k < 1024 && wcsncmp(real, L"\\\\?\\UNC\\", 8) && GetFileType(f) == FILE_TYPE_DISK && GetFileInformationByHandle(f, &i)
        && !(i.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_OFFLINE | FILE_ATTRIBUTE_RECALL_ON_OPEN | FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS))) {
        kind = i.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY ? 2 : 1;
        if (kind == 1) { DWORD got; ReadFile(f, head, (DWORD)room, &got, 0); }
    }
    CloseHandle(f);
    return kind;
}

// ---------------------------------------------------------------------------------------------------------------- the lens

/// Reads while other threads write to the same end. The end of a standard input does one thing at a time, so nothing may wait on it.
long long yobu_recv_beside(int fd, char *b, unsigned long long n) {
    static HANDLE news; if (!news && (!(news = CreateEventW(0, TRUE, FALSE, 0)) || WSAEventSelect((SOCKET)fd, news, FD_READ | FD_CLOSE))) return wrong();
    for (;;) {
        int k = recv((SOCKET)fd, b, n > 1 << 20 ? 1 << 20 : (int)n, 0); if (k >= 0) return k;
        k = wrong(); if (k != AGAIN) return k == GONE ? 0 : k;
        WSANETWORKEVENTS e; WaitForSingleObject(news, INFINITE); WSAEnumNetworkEvents((SOCKET)fd, news, &e);
        if (e.lNetworkEvents & FD_CLOSE) { k = recv((SOCKET)fd, b, n > 1 << 20 ? 1 << 20 : (int)n, 0); return k > 0 ? k : 0; }
    }
}
/// Its reader has made it an end that does not wait.
long long yobu_send_beside(int fd, const char *b, unsigned long long n) { long long k; while ((k = yobu_send(fd, b, n)) == AGAIN) Sleep(1); return k; }
/// This program works only when nothing else wants to, and never has more memory than `most`.
void yobu_behind(unsigned long long most) {
    SetPriorityClass(GetCurrentProcess(), IDLE_PRIORITY_CLASS);
    PROCESS_POWER_THROTTLING_STATE t = { PROCESS_POWER_THROTTLING_CURRENT_VERSION, PROCESS_POWER_THROTTLING_EXECUTION_SPEED, PROCESS_POWER_THROTTLING_EXECUTION_SPEED };
    SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &t, sizeof t);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION l = { 0 }; l.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_PROCESS_MEMORY; l.ProcessMemoryLimit = most;
    HANDLE j = CreateJobObjectW(0, 0); if (j && SetInformationJobObject(j, JobObjectExtendedLimitInformation, &l, sizeof l)) AssignProcessToJobObject(j, GetCurrentProcess());
}
