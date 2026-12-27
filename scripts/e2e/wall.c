// Starts a yobu-plug in ways that nobody else does. It needs the right to look into other programs. Only for plug.py.
//   wall dump HOST ARGS...             all memory that is not zero, before the request on stdin and while it runs
//   wall refuse NAME HOST ARGS...      becomes a HOST for which this system call does not work
//   wall unit HOST ARGS...             becomes a HOST with the rules of systemd/yobu.service that could keep a plugin from starting
//   wall change N TO FROM HOST ARGS... a HOST for which the bytes of FROM are in the file TO after its Nth step into or
//                                      out of the system. Ends with its exit code, or 100 when it has fewer steps.
//   wall orphan N HOST ARGS...         a HOST whose starter dies after its Nth step. Ends in the same way.
//   wall thread HOST ARGS...           a HOST that has a second thread from its first instruction on. Ends with its exit code.
//   wall rights N HOST ARGS...         what a HOST takes away with Landlock when the kernel says that it has version N of it
//   wall rights                        what this kernel can take away, and its version
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/ptrace.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/sched.h>
#include <linux/seccomp.h>

static char *none[] = {NULL};

static void need(int good, const char *what) {
	if (good) return;
	fprintf(stderr, "wall: %s: %s\n", what, strerror(errno));
	exit(2);
}

// The last word for a HOST is the number of the process that starts it.
static void starter(char **argv) {
	static char me[16];
	snprintf(me, sizeof me, "%d", getpid());
	while (argv[1]) argv++;
	*argv = me;
}

struct host { pid_t pid; int in, out; };

// Starts it with two files more than it should have, and waits until its wall is up.
static struct host start(char **argv, char **env) {
	int in[2], out[2], go[2], more[2];
	need(!pipe2(in, O_CLOEXEC) && !pipe2(out, O_CLOEXEC) && !pipe2(go, O_CLOEXEC) && !pipe2(more, O_CLOEXEC), "pipe");
	starter(argv);
	struct host h = {fork(), in[1], out[0]};
	if (!h.pid) {
		char b;
		if (read(go[0], &b, 1) != 1) _exit(2);
		dup2(in[0], 0);
		dup2(out[1], 1);
		dup2(more[1], 60);
		dup2(1, 61);
		prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_CLEAR_ALL, 0, 0, 0);
		execve(argv[0], argv, env);
		_exit(2);
	}
	need(h.pid > 0 && !ptrace(PTRACE_SEIZE, h.pid, 0, PTRACE_O_EXITKILL), "ptrace");
	close(in[0]);
	close(out[1]);
	close(more[1]);
	char b = 0;
	need(write(go[1], "g", 1) == 1 && read(h.out, &b, 1) == 1 && b == 'W', "no wall");
	// The other end of `more` is closed once the host has let go of it.
	need(read(more[0], &b, 1) == 0, "it kept a descriptor");
	return h;
}

static void stop(pid_t pid) {
	int s;
	need(!ptrace(PTRACE_INTERRUPT, pid, 0, 0) && waitpid(pid, &s, 0) == pid && WIFSTOPPED(s), "stop");
}

static void dump(pid_t pid) {
	static char page[4096], zero[4096];
	char name[64], line[512];
	snprintf(name, sizeof name, "/proc/%d/maps", pid);
	FILE *maps = fopen(name, "r");
	need(maps != NULL, "maps");
	while (fgets(line, sizeof line, maps)) {
		unsigned long from, to;
		char mode;
		need(sscanf(line, "%lx-%lx %c", &from, &to, &mode) == 3, "maps");
		if (mode != 'r' || strstr(line, "[vvar")) continue;
		for (; from < to; from += sizeof page) {
			struct iovec mine = {page, sizeof page}, its = {(void *)from, sizeof page};
			need(process_vm_readv(pid, &mine, 1, &its, 1, 0) == sizeof page, line);
			if (memcmp(page, zero, sizeof page)) fwrite(page, 1, sizeof page, stdout);
		}
	}
	fclose(maps);
}

static void put(char *to, char *from) {
	static char b[8 << 20];
	const int a = open(from, O_RDONLY | O_CLOEXEC), c = open(to, O_WRONLY | O_TRUNC | O_CLOEXEC);
	const ssize_t n = read(a, b, sizeof b);
	need(a >= 0 && c >= 0 && n > 0 && write(c, b, (size_t)n) == n, "change");
	close(a);
	close(c);
}

// Starts it and holds it at its first instruction. From there on every step into or out of the system can be seen.
static pid_t held(char **argv) {
	starter(argv);
	const pid_t pid = fork();
	if (!pid) {
		need(!ptrace(PTRACE_TRACEME, 0, 0, 0), "traceme");
		execve(argv[0], argv, none);
		_exit(2);
	}
	int s;
	need(waitpid(pid, &s, 0) == pid && WIFSTOPPED(s), "exec");
	need(!ptrace(PTRACE_SETOPTIONS, pid, 0, PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL), "options");
	return pid;
}

// Lets it take so many steps. 0: it has ended before.
static int steps(pid_t pid, long n) {
	int s;
	while (n--) {
		need(!ptrace(PTRACE_SYSCALL, pid, 0, 0) && waitpid(pid, &s, 0) == pid, "step");
		if (!WIFSTOPPED(s)) return 0;
		need(WSTOPSIG(s) == (SIGTRAP | 0x80), "a signal");
	}
	return 1;
}
static int code(int s) { return WIFEXITED(s) ? WEXITSTATUS(s) : 128 + WTERMSIG(s); }

static int change(long n, char *to, char *from, char **argv) {
	const pid_t pid = held(argv);
	if (!steps(pid, n)) return 100;
	put(to, from);
	int s;
	need(!ptrace(PTRACE_DETACH, pid, 0, 0) && waitpid(pid, &s, 0) == pid, "end");
	return code(s);
}

// Whoever looks at a process also hears of its end, so the starter is somebody else here.
static int orphan(long n, char **argv) {
	int go[2], who[2], s;
	pid_t pid;
	need(!pipe2(go, O_CLOEXEC) && !pipe2(who, O_CLOEXEC) && !prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0), "pipe");
	const pid_t parent = fork();
	if (!parent) {
		starter(argv);
		if (!(pid = fork())) {
			char b;
			if (read(go[0], &b, 1) != 1) _exit(2);
			execve(argv[0], argv, none);
			_exit(2);
		}
		need(write(who[1], &pid, sizeof pid) == sizeof pid, "write");
		for (;;) pause();
	}
	need(parent > 0 && read(who[0], &pid, sizeof pid) == sizeof pid, "fork");
	need(!ptrace(PTRACE_SEIZE, pid, 0, PTRACE_O_TRACESYSGOOD | PTRACE_O_TRACEEXEC | PTRACE_O_EXITKILL), "ptrace");
	need(write(go[1], "g", 1) == 1 && waitpid(pid, &s, 0) == pid && s >> 8 == (SIGTRAP | PTRACE_EVENT_EXEC << 8), "exec");
	const int more = steps(pid, n);
	need(!kill(parent, SIGKILL) && waitpid(parent, &s, 0) == parent, "the starter");
	if (!more) return 100;
	ptrace(PTRACE_DETACH, pid, 0, 0);                      // it may be dead already
	need(waitpid(pid, &s, 0) == pid && !WIFSTOPPED(s), "end");
	return code(s);
}

// What Landlock takes away: files, network, scopes, three that only say what is logged, and what a process may use.
struct rights { uint64_t of[7]; };
static int version(void) { return (int)syscall(SYS_landlock_create_ruleset, NULL, 0, 1); }

static int known(void) {
	struct rights all = {0};
	for (int i = 0; i < 7; i++) for (int bit = 0; bit < 64 && (i < 3 || i > 5); bit++) {
		struct rights one = {0};
		one.of[i] = 1ull << bit;
		const int fd = (int)syscall(SYS_landlock_create_ruleset, &one, sizeof one, 0);
		if (fd >= 0) all.of[i] |= one.of[i];
		if (fd >= 0) close(fd);
	}
	for (int i = 0; i < 7; i++) printf("%lx ", all.of[i]);
	printf("%x\n", version());
	return 0;
}

#if defined(__x86_64__)
static int rights(long version, char **argv) {
	const pid_t pid = held(argv);
	struct user_regs_struct r;
	for (int asked = 0;;) {
		need(steps(pid, 1) && !ptrace(PTRACE_GETREGS, pid, 0, &r), "it does not ask");
		if (r.orig_rax != SYS_landlock_create_ruleset) continue;
		if (r.rdi) break;
		if (!asked++) continue;
		r.rax = (unsigned long)version;
		need(!ptrace(PTRACE_SETREGS, pid, 0, &r), "version");
	}
	struct rights its = {0};
	need(r.rsi <= sizeof its, "it knows more than this program");
	struct iovec here = {&its, r.rsi}, there = {(void *)r.rdi, r.rsi};
	need(process_vm_readv(pid, &here, 1, &there, 1, 0) == (ssize_t)r.rsi, "its rights");
	for (int i = 0; i < 7; i++) printf("%lx ", its.of[i]);
	return 0;
}

static int thread(char **argv) {
	const pid_t pid = held(argv);
	struct user_regs_struct r, old;
	int s;
	need(!ptrace(PTRACE_GETREGS, pid, 0, &old), "registers");
	const long at = (long)old.rip, was = ptrace(PTRACE_PEEKTEXT, pid, at, 0);
	r = old;
	r.rax = SYS_clone;
	r.rdi = CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD | CLONE_PTRACE;      // which keeps the new one stopped
	r.rsi = r.rdx = r.r10 = r.r8 = 0;
	need(!ptrace(PTRACE_POKETEXT, pid, at, (was & ~0xffffl) | 0x050f /* syscall */) && !ptrace(PTRACE_SETREGS, pid, 0, &r), "call");
	need(!ptrace(PTRACE_SINGLESTEP, pid, 0, 0) && waitpid(pid, &s, 0) == pid && WIFSTOPPED(s) && !ptrace(PTRACE_GETREGS, pid, 0, &r) && (long)r.rax > 0, "clone");
	need(!ptrace(PTRACE_POKETEXT, pid, at, was) && !ptrace(PTRACE_SETREGS, pid, 0, &old) && !ptrace(PTRACE_DETACH, pid, 0, 0), "go on");
	while (waitpid(-1, &s, __WALL) != pid || WIFSTOPPED(s));
	return code(s);
}
#else
static int rights(long version, char **argv) { (void)version; (void)argv; need(0, "not here"); return 1; }
static int thread(char **argv) { (void)argv; need(0, "not here"); return 1; }
#endif

#define LOAD(at) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, at))
#define IF(v, yes, no) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (v), (yes), (no))
#if defined(__x86_64__)
#define MACHINE AUDIT_ARCH_X86_64
#else
#define MACHINE AUDIT_ARCH_AARCH64
#endif
#define PASS BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
#define FAIL(e) BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | (e))

static void filter(struct sock_filter *f, size_t n) {
	struct sock_fprog p = {n, f};
	need(!prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) && !syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &p), "filter");
}

// Every call that the start of a HOST needs. Where a word of it counts too, which one, or the C library's own would be meant.
static const struct { const char *name; int nr, at; unsigned value; } calls[] = {
	{"nothing", 9999, -1, 0}, {"mmap", SYS_mmap, -1, 0}, {"mprotect", SYS_mprotect, -1, 0}, {"munmap", SYS_munmap, -1, 0},
	{"no dump", SYS_prctl, 0, PR_SET_DUMPABLE}, {"no new rights", SYS_prctl, 0, PR_SET_NO_NEW_PRIVS}, {"no crash file", SYS_prlimit64, 1, RLIMIT_CORE},
	{"a time limit", SYS_prlimit64, 1, RLIMIT_CPU}, {"memfd_create", SYS_memfd_create, -1, 0}, {"sendfile", SYS_sendfile, -1, 0}, {"seals", SYS_fcntl, 1, F_ADD_SEALS},
	{"close_range", SYS_close_range, -1, 0}, {"signals", SYS_rt_sigaction, 0, 64}, {"no held signals", SYS_rt_sigprocmask, -1, 0}, {"a stack for signals", SYS_sigaltstack, -1, 0},
	{"no robust list", SYS_set_robust_list, 0, 0}, {"no word at its end", SYS_set_tid_address, 0, 0}, {"rseq", SYS_rseq, 2, 1},
	{"death with the starter", SYS_prctl, 0, PR_SET_PDEATHSIG}, {"getppid", SYS_getppid, -1, 0}, {"unshare", SYS_unshare, -1, 0},
	{"landlock_create_ruleset", SYS_landlock_create_ruleset, 2, 0}, {"landlock_restrict_self", SYS_landlock_restrict_self, -1, 0},
	{"seccomp", SYS_seccomp, -1, 0}, {"seccomp for one thread", SYS_seccomp, 1, 0},
#if defined(__x86_64__)
	{"no clock", SYS_prctl, 0, PR_SET_TSC}, {"no place for threads", SYS_arch_prctl, 1, 0},
#endif
};

int main(int argc, char **argv, char **env) {
	signal(SIGPIPE, SIG_IGN);
	alarm(20);
	if (argc >= 3 && !strcmp(argv[1], "dump")) {
		struct host h = start(argv + 2, env);
		stop(h.pid);
		dump(h.pid);
		need(!ptrace(PTRACE_CONT, h.pid, 0, 0), "continue");
		static char b[1 << 20];
		size_t n = fread(b, 1, sizeof b, stdin);
		need(write(h.in, b, n) == (ssize_t)n, "write");
		usleep(200000);
		stop(h.pid);
		dump(h.pid);
		return 0;
	}
	if (argc >= 4 && !strcmp(argv[1], "refuse")) {
		size_t i = 0;
		while (i < sizeof calls / sizeof *calls && strcmp(argv[2], calls[i].name)) i++;
		need(i < sizeof calls / sizeof *calls, argv[2]);
		struct sock_filter f[] = {
			LOAD(nr), IF((unsigned)calls[i].nr, 0, 3), LOAD(args[calls[i].at < 0 ? 0 : calls[i].at]), IF(calls[i].value, 0, calls[i].at >= 0), FAIL(ENOSYS), PASS,
		};
		filter(f, sizeof f / sizeof *f);
		alarm(0);
		execve(argv[3], argv + 3, none);
	}
	if (argc >= 3 && !strcmp(argv[1], "unit")) {
		// MemoryDenyWriteExecute: a newer systemd says it in this way, an older one with a filter. And
		// SystemCallArchitectures=native.
		prctl(65 /* PR_SET_MDWE */, 1, 0, 0, 0);
		struct sock_filter f[] = {
			LOAD(arch), IF(MACHINE, 1, 0), FAIL(EPERM),                                    //  0.. 2
			LOAD(nr), IF(SYS_mmap, 1, 0), IF(SYS_mprotect, 3, 5),                          //  3.. 5  -> 6, 9 or 11
			LOAD(args[2]), BPF_STMT(BPF_ALU | BPF_AND | BPF_K, PROT_WRITE | PROT_EXEC),    //  6.. 7
			IF(PROT_WRITE | PROT_EXEC, 3, 2),                                              //  8      -> 12 or 11
			LOAD(args[2]), BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 1, 0),          //  9..10  -> 12 or 11
			PASS, FAIL(EPERM),                                                             // 11..12
		};
		// RestrictSUIDSGID: a filter cannot see with which rights this one creates a file, so nobody may call it.
		struct sock_filter opens[] = { LOAD(nr), IF(SYS_openat2, 0, 1), FAIL(ENOSYS), PASS };
		filter(f, sizeof f / sizeof *f);
		filter(opens, sizeof opens / sizeof *opens);
		alarm(0);
		execve(argv[2], argv + 2, none);
	}
	if (argc >= 6 && !strcmp(argv[1], "change")) return change(atol(argv[2]), argv[3], argv[4], argv + 5);
	if (argc >= 4 && !strcmp(argv[1], "orphan")) return orphan(atol(argv[2]), argv + 3);
	if (argc >= 3 && !strcmp(argv[1], "thread")) return thread(argv + 2);
	if (argc >= 4 && !strcmp(argv[1], "rights")) return rights(atol(argv[2]), argv + 3);
	if (argc == 2 && !strcmp(argv[1], "rights")) return known();
	need(0, "nothing to do");
}
