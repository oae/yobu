// What `yobu-link` asks of Windows: who has the other end of a connection inside this computer.
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2ipdef.h>
#include <windows.h>
#include <iphlpapi.h>
#include <winternl.h>
#include <shellapi.h>
#include <stdlib.h>
#include <string.h>

/// How long each piece may take to come or to go.
void link_patience(int fd, int ms) { DWORD t = (DWORD)ms; setsockopt((SOCKET)fd, SOL_SOCKET, SO_RCVTIMEO, (char *)&t, sizeof t); setsockopt((SOCKET)fd, SOL_SOCKET, SO_SNDTIMEO, (char *)&t, sizeof t); }

/// The table of connections with their processes, for one kind of address. NULL when Windows does not say.
static void *table(int kind) {
    DWORD n = 16384;
    for (int i = 0; i < 8; i++) {
        void *b = malloc(n); if (!b) return 0;
        DWORD r = GetExtendedTcpTable(b, &n, FALSE, kind, TCP_TABLE_OWNER_PID_CONNECTIONS, 0); if (!r) return b;
        free(b); if (r != ERROR_INSUFFICIENT_BUFFER) return 0;
        n += 4096;
    }
    return 0;
}
/// The process whose end of the connection between these two ports lies at `port`. 0: there is none.
static DWORD pid_at(int port, int mine) {
    DWORD at = htons((u_short)port), from = htons((u_short)mine), pid = 0;
    MIB_TCPTABLE_OWNER_PID *a = table(AF_INET);
    if (a) for (DWORD i = 0; i < a->dwNumEntries && !pid; i++) { MIB_TCPROW_OWNER_PID *r = a->table + i; if (r->dwState == MIB_TCP_STATE_ESTAB && (r->dwLocalPort & 0xffff) == at && (r->dwRemotePort & 0xffff) == from && (r->dwLocalAddr & 0xff) == 127 && (r->dwRemoteAddr & 0xff) == 127) pid = r->dwOwningPid; }
    free(a); if (pid) return pid;
    MIB_TCP6TABLE_OWNER_PID *b = table(AF_INET6);
    if (b) for (DWORD i = 0; i < b->dwNumEntries && !pid; i++) {
        MIB_TCP6ROW_OWNER_PID *r = b->table + i; const IN6_ADDR *l = (const IN6_ADDR *)r->ucLocalAddr;
        // `::1`, or 127.x.y.z as an address of this kind.
        int inside = IN6_IS_ADDR_LOOPBACK(l) || (IN6_IS_ADDR_V4MAPPED(l) && l->u.Byte[12] == 127);
        if (r->dwState == MIB_TCP_STATE_ESTAB && inside && (r->dwLocalPort & 0xffff) == at && (r->dwRemotePort & 0xffff) == from) pid = r->dwOwningPid;
    }
    free(b); return pid;
}
static int is_mine(HANDLE p) {
    HANDLE a = 0, b = 0; BYTE x[256], y[256]; DWORD n = 0; int same = 0;
    if (OpenProcessToken(p, TOKEN_QUERY, &a) && OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &b))
        same = GetTokenInformation(a, TokenUser, x, sizeof x, &n) && GetTokenInformation(b, TokenUser, y, sizeof y, &n) && EqualSid(((TOKEN_USER *)x)->User.Sid, ((TOKEN_USER *)y)->User.Sid);
    if (a) CloseHandle(a);
    if (b) CloseHandle(b);
    return same;
}
static size_t put(char *out, size_t room, size_t at, const wchar_t *w) { int k = WideCharToMultiByte(CP_UTF8, 0, w, -1, out + at, (int)(room - at), 0, 0); return k > 0 ? at + (size_t)k : 0; }

typedef NTSTATUS(NTAPI *Query)(HANDLE, int, void *, ULONG, ULONG *);
/// Who has that end: the whole path of the program and the words it was started with, each with a zero behind it. The length of all that;
/// 0 when it belongs to somebody else or Windows does not say; -1 when nobody has it.
long long link_peer(int port, int mine, char *out, unsigned long long room) {
    DWORD pid = pid_at(port, mine); if (!pid) return -1;
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid); size_t at = 0;
    if (p && is_mine(p)) {
        wchar_t *path = malloc(65536); DWORD n = 32768; union { UNICODE_STRING s; char b[65600]; } *line = malloc(sizeof *line); ULONG got = 0;
        Query ask = (Query)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationProcess");
        if (path && line && ask && QueryFullProcessImageNameW(p, 0, path, &n) && (at = put(out, room, 0, path)) && ask(p, 60 /* its command line */, line, sizeof *line, &got) >= 0 && line->s.Buffer) {
            int many = 0; wchar_t *whole = calloc(line->s.Length / 2 + 1, 2);
            if (whole) memcpy(whole, line->s.Buffer, line->s.Length);
            wchar_t **words = whole && *whole ? CommandLineToArgvW(whole, &many) : 0;
            for (int i = 0; i < many && at; i++) at = put(out, room, at, words[i]);
            if (words) LocalFree(words);
            free(whole);
        }
        free(path); free(line);
    }
    if (p) CloseHandle(p);
    // It may have ended meanwhile, and its number be that of another program.
    return pid_at(port, mine) == pid ? (long long)at : -1;
}
