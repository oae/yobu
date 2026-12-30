// What Yobu's programs need of macOS to talk to each other and to be started, where Linux has a call of its own for it. The functions
// are those of `windows.c`, which says what each of them is for.
//
// Every end that a program waits for is a socket of this computer, without a name or in a folder that only the person can open. A number
// below zero is an error of the system.
#include <CoreServices/CoreServices.h>
#include <crt_externs.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <limits.h>
#include <mach/mach.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/poll.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

typedef unsigned long long u64;
static int wrong(void) { return errno ? -errno : -EIO; }
/// No program that is started gets this end, writing to one that nobody reads any more is an error and no signal, and it takes as much at
/// once as on Linux: here it would be 8 KB.
static int ours(int fd) {
    if (fd < 0) return wrong();
    int on = 1, room = 1 << 18; fcntl(fd, F_SETFD, FD_CLOEXEC); setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &room, sizeof room); setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &room, sizeof room); return fd;
}
static int place(struct sockaddr_un *a, const char *path, u64 n) {
    memset(a, 0, sizeof *a); a->sun_family = AF_UNIX; a->sun_len = sizeof *a; if (n >= sizeof a->sun_path) return 0;
    memcpy(a->sun_path, path, n); return 1;
}

int yobu_shut(int fd) { return close(fd) ? wrong() : 0; }
/// 1 when the program at the other end is one of the same person.
int yobu_peer_is_mine(int fd) { uid_t u; gid_t g; return !getpeereid(fd, &u, &g) && u == geteuid(); }
int yobu_pair(int *ends) {
    ends[0] = ends[1] = -1; if (socketpair(AF_UNIX, SOCK_STREAM, 0, ends)) return wrong();
    ours(ends[0]); ours(ends[1]); return 0;
}
int yobu_dial(const char *path, u64 n) {
    struct sockaddr_un a; if (!place(&a, path, n)) return -ENAMETOOLONG;
    int s = ours(socket(AF_UNIX, SOCK_STREAM, 0)); if (s < 0) return s;
    if (connect(s, (void *)&a, sizeof a)) { int e = wrong(); close(s); return e; }
    return s;
}
int yobu_listen(const char *path, u64 n, int many) {
    struct sockaddr_un a; if (!place(&a, path, n)) return -ENAMETOOLONG;
    int s = ours(socket(AF_UNIX, SOCK_STREAM, 0)); if (s < 0) return s;
    if (bind(s, (void *)&a, sizeof a) || chmod(a.sun_path, 0600) || listen(s, many)) { int e = wrong(); close(s); return e; }
    return s;
}
int yobu_accept(int fd) { return ours(accept(fd, 0, 0)); }
int yobu_twin(int fd) { int f = fcntl(fd, F_DUPFD_CLOEXEC, 64); return f < 0 ? wrong() : f; }
int yobu_never_wait(int fd) { int f = fcntl(fd, F_GETFL); return f < 0 || fcntl(fd, F_SETFL, f | O_NONBLOCK) ? wrong() : 0; }
long long yobu_send(int fd, const char *b, u64 n) { for (;;) { ssize_t k = send(fd, b, n, 0); if (k >= 0) return k; if (errno != EINTR) return wrong(); } }
long long yobu_recv(int fd, char *b, u64 n, int now) {
    for (;;) { ssize_t k = recv(fd, b, n, now ? MSG_DONTWAIT : 0); if (k >= 0) return k; if (errno == ECONNRESET) return 0; if (errno != EINTR) return wrong(); }
}
/// `all` is what `poll` takes. One below zero is none.
int yobu_wait(struct pollfd *all, u64 n, int ms) { int r = poll(all, (nfds_t)n, ms); if (r >= 0) return r; if (errno != EINTR) return wrong(); for (u64 i = 0; i < n; i++) all[i].revents = 0; return 0; }
int yobu_given(void) {
    int kind = 0; socklen_t size = sizeof kind; if (getsockopt(0, SOL_SOCKET, SO_TYPE, &kind, &size)) return -1;
    int fd = yobu_twin(0), none = open("/dev/null", O_RDWR); if (fd < 0 || none < 0) return -1;
    dup2(none, 0); dup2(none, 1); if (none > 2) close(none);
    return ours(fd);
}

// ---------------------------------------------------------------------------------------------------------------- memory

static void *_Atomic room_at;
void *yobu_room(u64 len) { void *p = mmap(0, len, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE | MAP_NORESERVE, -1, 0); if (p == MAP_FAILED) p = 0; room_at = p; return p; }
void *yobu_room_at(void) { return room_at; }
int yobu_room_use(void *at, u64 len) { (void)at; (void)len; return 0; }
/// Whole pages of 4 KB, as everywhere else in Yobu; those of the system may be larger, and what is over at the ends is written with zeros.
int yobu_room_clear(void *at, u64 len) {
    size_t page = (size_t)getpagesize(); char *from = at, *to = from + len, *a = (char *)(((size_t)from + page - 1) & ~(page - 1)), *b = (char *)((size_t)to & ~(page - 1));
    if (a >= b) { memset(from, 0, len); return 0; }
    memset(from, 0, (size_t)(a - from)); memset(b, 0, (size_t)(to - b));
    return mmap(a, (size_t)(b - a), PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE | MAP_NORESERVE | MAP_FIXED, -1, 0) == MAP_FAILED ? wrong() : 0;
}

// ---------------------------------------------------------------------------------------------------------------- programs

// Those that were started and are not collected yet. The number of one that is may be another's soon.
struct kid { int pid; int left; };
static struct kid kids[64]; static pthread_mutex_t birth = PTHREAD_MUTEX_INITIALIZER;
static void gather(void) { for (struct kid *k = kids; k < kids + 64; k++) if (k->pid && k->left && waitpid(k->pid, 0, WNOHANG)) k->pid = 0; }
static struct kid *kid_of(int pid) { for (struct kid *k = kids; k < kids + 64; k++) if (k->pid == pid && !k->left) return k; return 0; }

int yobu_start(const char *words, u64 size, int end) {
    int many = 0; for (u64 i = 0; i < size; i++) many += !words[i];
    char **argv = calloc((size_t)many + 1, sizeof *argv); if (!argv || !many) { free(argv); return -ENOMEM; }
    const char *w = words; for (int i = 0; i < many; i++) { argv[i] = (char *)w; w += strlen(w) + 1; }
    posix_spawn_file_actions_t a; posix_spawnattr_t t; sigset_t none, all; sigemptyset(&none); sigfillset(&all); sigdelset(&all, SIGKILL); sigdelset(&all, SIGSTOP);
    posix_spawn_file_actions_init(&a); posix_spawnattr_init(&t);
    // It gets these three and nothing else of this program.
    for (int i = 0; i < 3; i++) { if (end >= 0 && i < 2) posix_spawn_file_actions_adddup2(&a, end, i); else posix_spawn_file_actions_addopen(&a, i, "/dev/null", O_RDWR, 0); }
    posix_spawnattr_setsigmask(&t, &none); posix_spawnattr_setsigdefault(&t, &all);
    posix_spawnattr_setflags(&t, POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
    pthread_mutex_lock(&birth); gather();
    struct kid *k = kids; while (k < kids + 64 && k->pid) k++;
    pid_t pid = 0; int e = k == kids + 64 ? EAGAIN : posix_spawn(&pid, argv[0], &a, &t, argv, *_NSGetEnviron());
    if (!e) *k = (struct kid){ pid, 0 };
    pthread_mutex_unlock(&birth);
    posix_spawn_file_actions_destroy(&a); posix_spawnattr_destroy(&t); free(argv); return e ? -e : pid;
}
void yobu_leave(int process, int now) { pthread_mutex_lock(&birth); struct kid *k = kid_of(process); if (k) { if (now) kill(process, SIGKILL); k->left = 1; } gather(); pthread_mutex_unlock(&birth); }
int yobu_ended(int process) {
    pthread_mutex_lock(&birth); struct kid *k = kid_of(process); int gone = !k || waitpid(process, 0, WNOHANG) != 0; if (k && gone) k->pid = 0;
    gather(); pthread_mutex_unlock(&birth); return gone;
}
void yobu_kill(int process) { pthread_mutex_lock(&birth); if (kid_of(process)) kill(process, SIGKILL); pthread_mutex_unlock(&birth); }
/// The shelf takes the keyboard without coming to the front.
void yobu_let_front(int process) { (void)process; }

// ---------------------------------------------------------------------------------------------------------------- folders

struct watch { int out; char *dir; FSEventStreamRef s; struct watch *next; };
static struct watch *watches; static pthread_mutex_t watching = PTHREAD_MUTEX_INITIALIZER; static dispatch_queue_t news;
static void changed(ConstFSEventStreamRef s, void *p, size_t n, void *paths, const FSEventStreamEventFlags *f, const FSEventStreamEventId *id) {
    struct watch *w = p; (void)s; (void)id; size_t k = strlen(w->dir); char **all = paths;
    // It tells of the folders in this one as well, whose files do not count.
    for (size_t i = 0; i < n; i++) {
        const char *in = all[i]; if (!(f[i] & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)) && (strncmp(in, w->dir, k) || (in[k] && strchr(in + k + 1, '/')))) continue;
        send(w->out, "", 1, MSG_DONTWAIT); return;
    }
}
void yobu_watch(int out, const char *dir, u64 n, int itself) {
    char at[PATH_MAX], real[PATH_MAX]; struct stat st; if (n >= sizeof at) return;
    memcpy(at, dir, n); at[n] = 0;
    if ((itself ? lstat(at, &st) : stat(at, &st)) || !S_ISDIR(st.st_mode) || !realpath(at, real)) return;
    pthread_mutex_lock(&watching);
    struct watch *w = watches; while (w && (w->out != out || strcmp(w->dir, real))) w = w->next;
    if (!w && (w = calloc(1, sizeof *w)) && (w->dir = strdup(real))) {
        w->out = out; if (!news) news = dispatch_queue_create("yobu.news", DISPATCH_QUEUE_SERIAL);
        CFStringRef one = CFStringCreateWithFileSystemRepresentation(0, real); CFArrayRef all = one ? CFArrayCreate(0, (const void **)&one, 1, &kCFTypeArrayCallBacks) : 0;
        FSEventStreamContext c = { 0, w, 0, 0, 0 };
        if (all) w->s = FSEventStreamCreate(0, changed, &c, all, kFSEventStreamEventIdSinceNow, 0.02, kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot);
        if (w->s) { FSEventStreamSetDispatchQueue(w->s, news); FSEventStreamStart(w->s); w->next = watches; watches = w; } else { free(w->dir); free(w); }
        if (all) CFRelease(all);
        if (one) CFRelease(one);
    }
    pthread_mutex_unlock(&watching);
}
static void nothing(void *p) { (void)p; }
void yobu_unwatch(int out) {
    pthread_mutex_lock(&watching);
    for (struct watch **at = &watches; *at;) {
        struct watch *w = *at; if (w->out != out) { at = &w->next; continue; }
        *at = w->next; FSEventStreamStop(w->s); FSEventStreamInvalidate(w->s); FSEventStreamRelease(w->s);
        // One that is being told right now is told before this returns: the end closes next.
        dispatch_sync_f(news, 0, nothing); free(w->dir); free(w);
    }
    pthread_mutex_unlock(&watching);
}

// ---------------------------------------------------------------------------------------------------------------- files

/// Whether `path` is on a disk of this computer, by the list of what is mounted: to ask the path itself could wait for another computer.
static int near(const char *path) {
    struct statfs *all; int n = getfsstat(0, 0, MNT_NOWAIT), ok = 0; size_t best = 0; if (n <= 0 || !(all = calloc((size_t)n + 8, sizeof *all))) return 0;
    n = getfsstat(all, (int)(((size_t)n + 8) * sizeof *all), MNT_NOWAIT);
    for (int i = 0; i < n; i++) {
        const char *on = all[i].f_mntonname; size_t k = strlen(on); if (k == 1) k = 0;
        if (k + 1 < best || strncmp(path, on, k) || (path[k] && path[k] != '/')) continue;
        best = k + 1; ok = all[i].f_flags & MNT_LOCAL && strcmp(all[i].f_fstypename, "autofs") && !strstr(all[i].f_fstypename, "fuse");
    }
    free(all); return ok;
}
int yobu_look(const char *path, u64 n, unsigned char *head, u64 room) {
    char at[PATH_MAX], real[PATH_MAX]; struct stat a, b; memset(head, 0, room); if (n < 1 || n >= sizeof at || path[0] != '/') return 0;
    memcpy(at, path, n); at[n] = 0; if (strlen(at) != n || !near(at) || lstat(at, &a)) return 0;
    // Looked at before it is opened: opening a device can already do something. One that is only a name of a file in the cloud would be brought.
    if ((!S_ISREG(a.st_mode) && !S_ISDIR(a.st_mode)) || a.st_flags & SF_DATALESS) return 0;
    int fd = open(at, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC), kind = 0; if (fd < 0) return 0;
    // A folder on the way may have been a link to another computer.
    if (!fstat(fd, &b) && a.st_dev == b.st_dev && a.st_ino == b.st_ino && (a.st_mode & S_IFMT) == (b.st_mode & S_IFMT) && fcntl(fd, F_GETPATH, real) != -1 && near(real)) {
        kind = S_ISDIR(b.st_mode) ? 2 : 1; if (kind == 1 && pread(fd, head, room, 0) < 0) memset(head, 0, room);
    }
    close(fd); return kind;
}

// ---------------------------------------------------------------------------------------------------------------- the lens

static int until(int fd, short what) { struct pollfd p = { fd, what, 0 }; return poll(&p, 1, -1); }
long long yobu_recv_beside(int fd, char *b, u64 n) { long long k; while ((k = yobu_recv(fd, b, n, 0)) == -EAGAIN) until(fd, POLLIN); return k; }
long long yobu_send_beside(int fd, const char *b, u64 n) { long long k; while ((k = yobu_send(fd, b, n)) == -EAGAIN) until(fd, POLLOUT); return k; }
/// The system has no such limit for a program, so it looks by itself what it has.
static void *weigh(void *p) {
    u64 most = (u64)p;
    for (;;) { task_vm_info_data_t i; mach_msg_type_number_t n = TASK_VM_INFO_COUNT; if (!task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&i, &n) && i.phys_footprint > most) _exit(9); usleep(100000); }
    return 0;
}
void yobu_behind(u64 most) {
    setpriority(PRIO_DARWIN_PROCESS, 0, PRIO_DARWIN_BG);
    pthread_t t; if (!pthread_create(&t, 0, weigh, (void *)most)) pthread_detach(t);
}
