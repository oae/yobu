// Starts a yobu-plug in ways that nobody else does. It needs the right to look into other programs. Only for plug.py.
//   wall dump HOST ARGS...             all memory that is not zero, before the request on stdin and while it runs
//   wall refuse NAME HOST ARGS...      becomes a HOST for which this system call does not work
//   wall unit HOST ARGS...             becomes a HOST with the rules of systemd/yobu.service that are about memory with code
//   wall change N TO FROM HOST ARGS... a HOST for which the bytes of FROM are in the file TO after its Nth step into or
//                                      out of the system. Ends with its exit code, or 100 when it has fewer steps.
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
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>

static char *none[] = {NULL};

static void need(int good, const char *what) {
	if (good) return;
	fprintf(stderr, "wall: %s: %s\n", what, strerror(errno));
	exit(2);
}

struct host { pid_t pid; int in, out; };

// Starts it with two files more than it should have, and waits until its wall is up.
static struct host start(char **argv, char **env) {
	int in[2], out[2], go[2], more[2];
	need(!pipe2(in, O_CLOEXEC) && !pipe2(out, O_CLOEXEC) && !pipe2(go, O_CLOEXEC) && !pipe2(more, O_CLOEXEC), "pipe");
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

static int change(long steps, char *to, char *from, char **argv) {
	const pid_t pid = fork();
	if (!pid) {
		need(!ptrace(PTRACE_TRACEME, 0, 0, 0), "traceme");
		execve(argv[0], argv, none);
		_exit(2);
	}
	int s;
	need(waitpid(pid, &s, 0) == pid && WIFSTOPPED(s), "exec");
	need(!ptrace(PTRACE_SETOPTIONS, pid, 0, PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL), "options");
	for (long i = 0; i < steps; i++) {
		need(!ptrace(PTRACE_SYSCALL, pid, 0, 0) && waitpid(pid, &s, 0) == pid, "step");
		if (!WIFSTOPPED(s)) return 100;
		need(WSTOPSIG(s) == (SIGTRAP | 0x80), "a signal");
	}
	put(to, from);
	need(!ptrace(PTRACE_DETACH, pid, 0, 0) && waitpid(pid, &s, 0) == pid, "end");
	return WIFEXITED(s) ? WEXITSTATUS(s) : 128 + WTERMSIG(s);
}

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

// Behind the name, for the calls that only fail with this third word: only so is the one of the program itself meant.
static const struct { const char *name; int nr; unsigned third; } calls[] = {
	{"nothing", 9999, 0}, {"mmap", SYS_mmap, 0}, {"mprotect", SYS_mprotect, 0}, {"munmap", SYS_munmap, 0}, {"prctl", SYS_prctl, 0}, {"prlimit64", SYS_prlimit64, 0},
	{"seccomp", SYS_seccomp, 0}, {"close_range", SYS_close_range, 0}, {"landlock_restrict_self", SYS_landlock_restrict_self, 0}, {"memfd_create", SYS_memfd_create, 0},
	{"fcntl", SYS_fcntl, 0}, {"sendfile", SYS_sendfile, 0}, {"rseq", SYS_rseq, 1},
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
			LOAD(nr), IF((unsigned)calls[i].nr, 0, 3), LOAD(args[2]), IF(calls[i].third, 0, calls[i].third ? 1 : 0), FAIL(ENOSYS), PASS,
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
		filter(f, sizeof f / sizeof *f);
		alarm(0);
		execve(argv[2], argv + 2, none);
	}
	if (argc >= 6 && !strcmp(argv[1], "change")) return change(atol(argv[2]), argv[3], argv[4], argv + 5);
	need(0, "nothing to do");
}
