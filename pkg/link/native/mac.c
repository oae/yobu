// What `yobu-link` asks of macOS: who has the other end of a connection inside this computer. `peer.c` is the same for Windows.
#include <arpa/inet.h>
#include <libproc.h>
#include <netinet/in.h>
#include <netinet/tcp_fsm.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <unistd.h>

void link_patience(int fd, int ms) { struct timeval t = { ms / 1000, ms % 1000 * 1000 }; setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t); setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof t); }

static int inside(const struct in_sockinfo *i) {
    if (i->insi_vflag & INI_IPV4) return (ntohl(i->insi_laddr.ina_46.i46a_addr4.s_addr) >> 24) == 127;
    const struct in6_addr *a = &i->insi_laddr.ina_6; return IN6_IS_ADDR_LOOPBACK(a) || (IN6_IS_ADDR_V4MAPPED(a) && a->s6_addr[12] == 127);
}
/// Whether that process has the end at `port` of the connection between these two ports.
static int has(pid_t pid, int port, int mine) {
    int n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, 0, 0), found = 0; if (n <= 0) return 0;
    n += 32 * PROC_PIDLISTFD_SIZE; struct proc_fdinfo *all = malloc((size_t)n); if (!all) return 0;
    n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, all, n) / PROC_PIDLISTFD_SIZE;
    for (int i = 0; i < n && !found; i++) {
        struct socket_fdinfo s; if (all[i].proc_fdtype != PROX_FDTYPE_SOCKET || proc_pidfdinfo(pid, all[i].proc_fd, PROC_PIDFDSOCKETINFO, &s, sizeof s) != sizeof s || s.psi.soi_kind != SOCKINFO_TCP) continue;
        const struct tcp_sockinfo *t = &s.psi.soi_proto.pri_tcp;
        found = t->tcpsi_state == TCPS_ESTABLISHED && ntohs((unsigned short)t->tcpsi_ini.insi_lport) == port && ntohs((unsigned short)t->tcpsi_ini.insi_fport) == mine && inside(&t->tcpsi_ini);
    }
    free(all); return found;
}
/// Only the person's own processes can be asked. One of somebody else is not found, and does not count.
static pid_t pid_at(int port, int mine) {
    int n = proc_listpids(PROC_UID_ONLY, getuid(), 0, 0); if (n <= 0) return 0;
    n += 64 * (int)sizeof(pid_t); pid_t *all = malloc((size_t)n), pid = 0; if (!all) return 0;
    n = proc_listpids(PROC_UID_ONLY, getuid(), all, n) / (int)sizeof *all;
    for (int i = 0; i < n && !pid; i++) if (all[i] > 0 && has(all[i], port, mine)) pid = all[i];
    free(all); return pid;
}
/// Who has that end: the whole path of the program and the words it was started with, each with a zero behind it. The length of all that;
/// 0 when macOS does not say; -1 when nobody has it.
long long link_peer(int port, int mine, char *out, unsigned long long room) {
    pid_t pid = pid_at(port, mine); if (!pid) return -1;
    char path[PROC_PIDPATHINFO_MAXSIZE]; size_t at = 0; int k = proc_pidpath(pid, path, sizeof path);
    if (k > 0 && (size_t)k + 1 < room) {
        memcpy(out, path, (size_t)k); out[k] = 0; at = (size_t)k + 1;
        int name[3] = { CTL_KERN, KERN_PROCARGS2, pid }; size_t n = 1 << 20; char *b = malloc(n); int many = 0;
        if (b && !sysctl(name, 3, b, &n, 0, 0) && n > sizeof many) {
            // Their number, the path, zeros, and then the words.
            memcpy(&many, b, sizeof many); const char *p = b + sizeof many, *end = b + n;
            while (p < end && *p) p++;
            while (p < end && !*p) p++;
            for (int i = 0; i < many && p < end; i++) { size_t w = strnlen(p, (size_t)(end - p)); if (at + w + 1 > room) { at = 0; break; } memcpy(out + at, p, w); out[at + w] = 0; at += w + 1; p += w + 1; }
        }
        free(b);
    }
    // It may have ended meanwhile, and its number be that of another program.
    return has(pid, port, mine) ? (long long)at : -1;
}
