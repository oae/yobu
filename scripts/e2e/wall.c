// Plays the native code of a plugin that broke out of the JavaScript engine: takes a yobu-plug whose wall is up, puts
// machine code into it and lets that run. It needs the right to look into other programs. Only for scripts/e2e/plug.py.
//   wall calls HOST          for every line `ENTRY NUMBER FIRST` one process makes that system call; what came of it
//   wall dump HOST ARGS...   all memory that is not zero, before the request on stdin and while it runs
//   wall refuse NAME HOST    becomes a HOST for which this system call does not exist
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
#include <sys/prctl.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <linux/filter.h>
#include <linux/seccomp.h>

static char *none[] = {NULL};
static char doing[80] = "a dump of its memory\n";

static void late(int s) {
	(void)s;
	static const char what[] = "wall: ten seconds went by with ";
	if (write(2, what, sizeof what - 1) < 0 || write(2, doing, strlen(doing)) < 0) _exit(3);
	_exit(2);
}

static void need(int good, const char *what) {
	if (good) return;
	fprintf(stderr, "wall: %s: %s\n", what, strerror(errno));
	exit(2);
}

struct host { pid_t pid; int in, out; };

// Starts it with two files more than it should have, and waits until its wall is up.
static struct host start(char **argv, char **env) {
	alarm(10);                      // for this one, whatever comes of it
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
	close(go[0]);
	close(go[1]);
	close(more[0]);
	return h;
}

static void stop(pid_t pid) {
	int s;
	need(!ptrace(PTRACE_INTERRUPT, pid, 0, 0) && waitpid(pid, &s, 0) == pid && WIFSTOPPED(s), "stop");
}

static void call(char *path, int entry, unsigned long nr, unsigned long first) {
	snprintf(doing, sizeof doing, "call %lu by way %d, first word %lu\n", nr, entry, first);
#if defined(__x86_64__)
	char *argv[] = {path, NULL};
	struct host h = start(argv, none);
	stop(h.pid);
	// Only now: while it still runs it reads this itself, and then the read tried below has nothing to read.
	need(write(h.in, "made up!", 8) == 8, "write");
	struct user_regs_struct r;
	need(!ptrace(PTRACE_GETREGS, h.pid, 0, &r), "registers");
	unsigned long to = r.rsp - 4096;
	r.rax = nr;
	r.orig_rax = -1;                // it was in the middle of a read
	r.rdi = r.rbx = first;
	r.rsi = r.rcx = to;
	r.rdx = 8;
	r.r10 = r.r8 = r.r9 = r.rbp = 0;
	need(!ptrace(PTRACE_POKETEXT, h.pid, r.rip, entry == 32 ? 0xcc80cdul : 0xcc050ful) && !ptrace(PTRACE_SETREGS, h.pid, 0, &r) && !ptrace(PTRACE_CONT, h.pid, 0, 0), "code");
	int s;
	need(waitpid(h.pid, &s, 0) == h.pid, "wait");
	if (WIFEXITED(s)) printf("exit %d\n", WEXITSTATUS(s));
	else if (WIFSIGNALED(s)) printf("SIG%s%s\n", sigabbrev_np(WTERMSIG(s)), WCOREDUMP(s) ? " and a crash file" : "");
	else if (WSTOPSIG(s) != SIGTRAP) printf("SIG%s\n", sigabbrev_np(WSTOPSIG(s)));
	else {
		need(!ptrace(PTRACE_GETREGS, h.pid, 0, &r), "registers");
		printf("returned %ld\n", (long)r.rax);
	}
	if (WIFSTOPPED(s)) {
		kill(h.pid, SIGKILL);
		waitpid(h.pid, &s, 0);
	}
	close(h.in);
	close(h.out);
#else
	(void)path, (void)entry, (void)nr, (void)first;
	need(0, "written for x86-64 only");
#endif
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

static const struct { const char *name; int nr; } calls[] = {
	{"nothing", 9999}, {"mmap", SYS_mmap}, {"mprotect", SYS_mprotect}, {"munmap", SYS_munmap}, {"rt_sigaction", SYS_rt_sigaction},
	{"sigaltstack", SYS_sigaltstack}, {"prctl", SYS_prctl}, {"prlimit64", SYS_prlimit64}, {"seccomp", SYS_seccomp},
	{"close_range", SYS_close_range}, {"landlock_restrict_self", SYS_landlock_restrict_self},
};

int main(int argc, char **argv, char **env) {
	signal(SIGPIPE, SIG_IGN);
	signal(SIGALRM, late);
	if (argc == 3 && !strcmp(argv[1], "calls")) {
		int entry;
		unsigned long nr, first;
		while (scanf("%d %lu %lu", &entry, &nr, &first) == 3) call(argv[2], entry, nr, first);
		return 0;
	}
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
	if (argc == 4 && !strcmp(argv[1], "refuse")) {
		int nr = -1;
		for (size_t i = 0; i < sizeof calls / sizeof calls[0]; i++) if (!strcmp(argv[2], calls[i].name)) nr = calls[i].nr;
		need(nr >= 0, argv[2]);
		struct sock_filter f[] = {
			BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
			BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, nr, 0, 1),
			BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | ENOSYS),
			BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
		};
		struct sock_fprog p = {sizeof f / sizeof f[0], f};
		need(!prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) && !syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &p), "filter");
		execve(argv[3], argv + 3, none);
	}
	need(0, "nothing to do");
}
