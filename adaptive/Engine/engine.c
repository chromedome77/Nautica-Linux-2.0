/* engine.c - what engine.h promises. */
#define _GNU_SOURCE
#include "engine.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <gio/gio.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

void pk_free(void *p) { free(p); }

int32_t pae_affinity_get(int32_t pid, uint64_t mask[PAE_WORDS]) {
	memset(mask, 0, PAE_WORDS * 8);
	return sched_getaffinity(pid, PAE_WORDS * 8, (cpu_set_t *)mask) ? -1 : 1;
}
int32_t pae_affinity_set(int32_t pid, const uint64_t from[PAE_WORDS], const uint64_t to[PAE_WORDS]) {
	char path[64];
	snprintf(path, sizeof path, "/proc/%d/task", pid);
	int32_t changed = 0;
	for (int round = 0; round < 3; round++) { /* a thread may start others meanwhile */
		DIR *d = opendir(path);
		if (!d)
			return changed ? changed : -1;
		int32_t now = 0;
		for (struct dirent *e; (e = readdir(d));) {
			int tid = atoi(e->d_name);
			uint64_t has[PAE_WORDS];
			if (tid > 0 && pae_affinity_get(tid, has) > 0 && !memcmp(has, from, sizeof has) && !sched_setaffinity(tid, PAE_WORDS * 8, (const cpu_set_t *)to))
				now++;
		}
		closedir(d);
		changed += now;
		if (!now)
			break;
	}
	return changed;
}
bool pae_is_mine(int32_t pid) {
	char path[64];
	struct stat s;
	snprintf(path, sizeof path, "/proc/%d", pid);
	return !stat(path, &s) && s.st_uid == geteuid();
}
uint64_t pae_started(int32_t pid) {
	char path[64], text[1024];
	snprintf(path, sizeof path, "/proc/%d/stat", pid);
	int f = open(path, O_RDONLY | O_CLOEXEC);
	if (f < 0)
		return 0;
	ssize_t n = read(f, text, sizeof text - 1);
	close(f);
	if (n <= 0)
		return 0;
	text[n] = 0;
	char *p = strrchr(text, ')'); /* the name may hold spaces and brackets. Field 3 comes next, and 22 is wanted. */
	for (int field = 2; p && field < 22; field++)
		p = strchr(p + 1, ' ');
	return p ? strtoull(p + 1, NULL, 10) : 0;
}
int32_t pae_group(int32_t pid) { return getpgid(pid); }
double pae_used(int32_t pid) {
	char path[64], text[1024];
	snprintf(path, sizeof path, "/proc/%d/stat", pid);
	int f = open(path, O_RDONLY | O_CLOEXEC);
	if (f < 0)
		return 0;
	ssize_t n = read(f, text, sizeof text - 1);
	close(f);
	if (n <= 0)
		return 0;
	text[n] = 0;
	char *p = strrchr(text, ')');
	for (int field = 2; p && field < 14; field++)
		p = strchr(p + 1, ' ');
	unsigned long long own = 0, kernel = 0, children = 0, theirs = 0;
	if (!p || sscanf(p, " %llu %llu %llu %llu", &own, &kernel, &children, &theirs) != 4)
		return 0;
	return (double)(own + kernel + children + theirs) / sysconf(_SC_CLK_TCK);
}

int32_t pae_pressure(const char *what, int32_t stall, int32_t window) {
	char path[64], text[64];
	snprintf(path, sizeof path, "/proc/pressure/%s", what);
	int f = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC);
	if (f < 0)
		return -1;
	int n = snprintf(text, sizeof text, "some %d %d", stall, window);
	if (write(f, text, n + 1) < 0) {
		close(f);
		return -1;
	}
	return f;
}
int32_t pae_watch(const char *folder) {
	int f = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
	if (f >= 0 && inotify_add_watch(f, folder, IN_CLOSE_WRITE | IN_MOVED_TO | IN_ONLYDIR) < 0) {
		close(f);
		return -1;
	}
	return f;
}
uint32_t pae_wait(const int32_t *d, int32_t count, int32_t milliseconds) {
	struct pollfd p[31];
	if (count > 31)
		count = 31;
	for (int i = 0; i < count; i++)
		p[i] = (struct pollfd){.fd = d[i], .events = i ? POLLPRI : POLLIN};
	if (poll(p, count, milliseconds) <= 0)
		return 0;
	uint32_t bits = 0;
	for (int i = 0; i < count; i++) {
		if (!(p[i].revents & p[i].events))
			continue;
		bits |= 1u << i;
		if (!i) { /* a file changed: all news at once */
			char news[4096];
			while (read(d[i], news, sizeof news) > 0)
				;
		}
	}
	return bits;
}

static GDBusConnection *bus(void) {
	static GDBusConnection *c; /* it stays open, because the profile is held only as long as it is */
	if (!c && (c = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, NULL)))
		g_dbus_connection_set_exit_on_close(c, FALSE);
	return c;
}
#define PROFILES "org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles"
uint32_t pae_power_hold(const char *profile) {
	if (!bus())
		return 0;
	GVariant *r = g_dbus_connection_call_sync(bus(), PROFILES, "org.freedesktop.UPower.PowerProfiles", "HoldProfile",
		g_variant_new("(sss)", profile, "Tried or chosen by Pacific Adaptive Engine", "local.pacific.Adaptive"), G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, NULL);
	uint32_t cookie = 0;
	if (r) {
		g_variant_get(r, "(u)", &cookie);
		g_variant_unref(r);
	}
	return cookie;
}
void pae_power_release(uint32_t cookie) {
	if (!cookie || !bus())
		return;
	GVariant *r = g_dbus_connection_call_sync(bus(), PROFILES, "org.freedesktop.UPower.PowerProfiles", "ReleaseProfile", g_variant_new("(u)", cookie), NULL, G_DBUS_CALL_FLAGS_NONE, 3000, NULL, NULL);
	if (r)
		g_variant_unref(r);
}
char *pae_power_now(void) {
	if (!bus())
		return NULL;
	GVariant *r = g_dbus_connection_call_sync(bus(), PROFILES, "org.freedesktop.DBus.Properties", "Get", g_variant_new("(ss)", "org.freedesktop.UPower.PowerProfiles", "ActiveProfile"),
		G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, NULL), *v = NULL;
	char *text = NULL;
	if (r) {
		g_variant_get(r, "(v)", &v);
		text = g_variant_is_of_type(v, G_VARIANT_TYPE_STRING) ? strdup(g_variant_get_string(v, NULL)) : NULL;
		g_variant_unref(v);
		g_variant_unref(r);
	}
	return text;
}

int32_t pae_start(const char *const *words, const char *folder, bool bound, int32_t *output) {
	int say[2], fault[2];
	*output = -1;
	if (pipe2(say, O_CLOEXEC))
		return -1;
	if (pipe2(fault, O_CLOEXEC)) {
		close(say[0]), close(say[1]);
		return -1;
	}
	signal(SIGCHLD, SIG_DFL); /* if it were ignored, nobody could learn how a program ended */
	pid_t parent = getpid(), pid = fork();
	if (!pid) { /* only calls that are allowed after fork in a program with threads */
		sigset_t none;
		sigemptyset(&none);
		for (int n = 1; n < NSIG; n++)
			signal(n, SIG_DFL);
		sigprocmask(SIG_SETMASK, &none, NULL);
		setpgid(0, 0);
		prctl(PR_SET_TIMERSLACK, 50000UL, 0, 0, 0); /* the engine likes to be woken up late, the program shall not */
		if (bound && (prctl(PR_SET_PDEATHSIG, SIGKILL), getppid() != parent))
			_exit(127);
		int empty = open("/dev/null", O_RDWR);
		if (empty >= 0 && dup2(empty, 0) == 0 && dup2(say[1], 1) == 1 && dup2(empty, 2) == 2 && (!folder || !chdir(folder)))
			execv(words[0], (char *const *)words);
		int why = errno;
		while (write(fault[1], &why, sizeof why) < 0 && errno == EINTR)
			;
		_exit(127);
	}
	close(say[1]), close(fault[1]);
	int why = 0;
	ssize_t n = 0;
	if (pid > 0) {
		setpgid(pid, pid);
		while ((n = read(fault[0], &why, sizeof why)) < 0 && errno == EINTR) /* it closes when the program runs */
			;
	}
	close(fault[0]);
	if (pid < 0 || n > 0) {
		if (pid > 0)
			while (waitpid(pid, NULL, 0) < 0 && errno == EINTR)
				;
		close(say[0]);
		errno = why;
		return -1;
	}
	*output = say[0];
	return pid;
}
static double now(void);
char *pae_finish(int32_t pid, int32_t output, int32_t milliseconds, int32_t *status) {
	enum { MOST = 16 << 20 };
	size_t room = 65536, used = 0;
	char *text = malloc(room), lost[4096];
	int how = 0, ended = 0, end = (int)syscall(SYS_pidfd_open, pid, 0);
	double until = now() + milliseconds;
	*status = -1;
	fcntl(output, F_SETFL, fcntl(output, F_GETFL) | O_NONBLOCK);
	for (bool open_ = true; open_ || !ended;) {
		double left = until - now();
		if (left <= 0) {
			if (ended) /* something that it started still holds the pipe */
				break;
			kill(-pid, SIGKILL), kill(pid, SIGKILL);
			for (int i = 0; i < 200 && waitpid(pid, NULL, WNOHANG) == 0; i++) /* nobody can be made to end during a call that the kernel doesn't break off */
				nanosleep(&(struct timespec){0, 10000000}, NULL);
			ended = -1;
			break;
		}
		struct pollfd p[2] = {{.fd = open_ ? output : -1, .events = POLLIN}, {.fd = ended ? -1 : end, .events = POLLIN}};
		int step = end < 0 && !ended && left > 20 ? 20 : (int)left + 1;
		if (poll(p, 2, step) < 0)
			nanosleep(&(struct timespec){0, 10000000}, NULL);
		while (open_) {
			bool full = !text || used + 1 >= room;
			if (full && text && room < MOST) {
				char *more = realloc(text, room * 2);
				if (more)
					text = more, room *= 2, full = false;
			}
			ssize_t n = full ? read(output, lost, sizeof lost) : read(output, text + used, room - used - 1);
			if (n > 0)
				used += full ? 0 : (size_t)n;
			else if (!n || (errno != EINTR && errno != EAGAIN))
				open_ = false;
			else if (errno == EAGAIN)
				break;
			if (now() > until)
				break;
		}
		if (!ended) {
			pid_t w = waitpid(pid, &how, WNOHANG);
			if (w == pid || (w < 0 && errno == ECHILD)) {
				ended = 1;
				*status = w < 0 ? -1 : WIFEXITED(how) ? WEXITSTATUS(how) : 128 + WTERMSIG(how);
				if (now() + 300 < until) /* what is still in the pipe comes at once */
					until = now() + 300;
			}
		}
	}
	if (end >= 0)
		close(end);
	close(output);
	if (text)
		text[used] = 0;
	return text;
}

void pae_calm(void) { prctl(PR_SET_TIMERSLACK, 100000000UL, 0, 0, 0); }
void pae_tell(const char *state) {
	const char *path = getenv("NOTIFY_SOCKET");
	struct sockaddr_un a = {.sun_family = AF_UNIX};
	if (!path || !*path || strlen(path) >= sizeof a.sun_path)
		return;
	strcpy(a.sun_path, path);
	if (*path == '@')
		a.sun_path[0] = 0;
	int s = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
	if (s < 0)
		return;
	sendto(s, state, strlen(state), MSG_NOSIGNAL, (struct sockaddr *)&a, offsetof(struct sockaddr_un, sun_path) + strlen(path));
	close(s);
}
static bool whole(int f, const char *text) {
	size_t n = strlen(text);
	while (n) {
		ssize_t w = write(f, text, n);
		if (w < 0 && errno == EINTR)
			continue;
		if (w <= 0)
			return false;
		text += w, n -= w;
	}
	return true;
}
bool pae_save(const char *path, const char *text) {
	char temporary[4096], folder[4096];
	if (snprintf(temporary, sizeof temporary, "%s.%d.new", path, getpid()) >= (int)sizeof temporary)
		return false;
	int f = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600);
	if (f < 0)
		return false;
	bool good = whole(f, text) && !fsync(f);
	good = !close(f) && good;
	if (!good || rename(temporary, path)) {
		unlink(temporary);
		return false;
	}
	strcpy(folder, path);
	char *slash = strrchr(folder, '/');
	if (slash && slash != folder) {
		*slash = 0;
		int d = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
		if (d >= 0) {
			fsync(d);
			close(d);
		}
	}
	return true;
}
bool pae_append(const char *path, const char *line) {
	int f = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0600);
	if (f < 0)
		return false;
	bool good = whole(f, line) && !fsync(f);
	return !close(f) && good;
}

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
static int order(const void *a, const void *b) { double d = *(const double *)a - *(const double *)b; return d > 0 ? 1 : d < 0 ? -1 : 0; }
double pae_probe(int32_t rounds) {
	double t[256];
	if (rounds > 256)
		rounds = 256;
	unsigned long slack = prctl(PR_GET_TIMERSLACK);
	prctl(PR_SET_TIMERSLACK, 50000UL, 0, 0, 0);
	for (int i = 0; i < rounds; i++) {
		struct timespec w = {0, 1000000};
		double began = now();
		nanosleep(&w, NULL);
		volatile double x __attribute__((unused)) = 0;
		for (int k = 0; k < 200000; k++)
			x += k;
		t[i] = now() - began - 1;
	}
	prctl(PR_SET_TIMERSLACK, slack, 0, 0, 0);
	qsort(t, rounds, sizeof *t, order);
	return t[rounds * 95 / 100];
}

static volatile bool enough;
static struct { _Alignas(64) uint64_t done, wrong; } count[256];
static uint64_t unit(uint64_t x) { /* memory and arithmetic, always with the same answer */
	static __thread uint64_t room[1 << 15];
	for (int i = 0; i < 1 << 15; i++)
		room[i] = x + i;
	for (int i = 0; i < 1 << 17; i++) {
		uint64_t *p = &room[(x >> 7) & ((1 << 15) - 1)];
		x = (x ^ *p) * 0x9e3779b97f4a7c15u + i;
		*p = x;
	}
	return x;
}
static uint64_t right;
static void *busy(void *number) {
	int me = (int)(intptr_t)number;
	while (!enough) {
		uint64_t answer = unit(42);
		if (answer != right)
			__atomic_add_fetch(&count[me].wrong, 1, __ATOMIC_RELAXED);
		__atomic_add_fetch(&count[me].done, 1, __ATOMIC_RELAXED);
	}
	return NULL;
}
static uint64_t all(bool wrong) {
	uint64_t n = 0;
	for (int i = 0; i < 256; i++)
		n += __atomic_load_n(wrong ? &count[i].wrong : &count[i].done, __ATOMIC_RELAXED);
	return n;
}
void pae_mark(int32_t pid) { kill(pid, SIGRTMIN); } /* these wait in line, others of the same kind would become one */
int32_t pae_work(int32_t threads) {
	enum { MARKS = 256 };
	pthread_t t[256];
	double when[MARKS];
	uint64_t what[MARKS];
	int marks = 0, n = 0;
	sigset_t wanted;
	sigemptyset(&wanted), sigaddset(&wanted, SIGRTMIN), sigaddset(&wanted, SIGTERM), sigaddset(&wanted, SIGALRM);
	pthread_sigmask(SIG_BLOCK, &wanted, NULL); /* the threads inherit it, and this one waits for them */
	if (threads > 256)
		threads = 256;
	alarm(30); /* never forgotten */
	prctl(PR_SET_PDEATHSIG, SIGTERM);
	right = unit(42);
	double began = now();
	for (; n < threads; n++)
		if (pthread_create(&t[n], NULL, busy, (void *)(intptr_t)n))
			break;
	for (bool over = false; !over || marks < MARKS;) { /* the end is told before marks that came earlier, so those are fetched, too */
		int s = over ? sigtimedwait(&wanted, NULL, &(struct timespec){0}) : sigwaitinfo(&wanted, NULL);
		if (s == SIGRTMIN && marks < MARKS)
			when[marks] = now() - began, what[marks++] = all(false);
		else if (s > 0 && s != SIGRTMIN)
			over = true;
		else if (over && (s > 0 || errno != EINTR))
			break;
	}
	enough = true;
	for (int i = 0; i < n; i++)
		pthread_join(t[i], NULL);
	printf("%.3f %llu\n", all(false) / (now() - began) * 1000, (unsigned long long)all(true));
	for (int i = 0; i < marks; i++)
		printf("%.3f %llu\n", when[i], (unsigned long long)what[i]);
	return all(true) ? 1 : 0;
}
int32_t pae_pictures(void) {
	enum { MARKS = 256 };
	const double each = 1000.0 / 120;
	long shown = 0, late = 0, at[MARKS][2];
	int marks = 0;
	static volatile uint64_t keep;
	(void)keep; /* only written, so that the work is not left out */
	sigset_t wanted;
	sigemptyset(&wanted), sigaddset(&wanted, SIGTERM), sigaddset(&wanted, SIGRTMIN);
	pthread_sigmask(SIG_BLOCK, &wanted, NULL);
	alarm(30); /* never forgotten */
	double next = now() + each;
	for (bool over = false;;) {
		double left = over || next < now() ? 0 : next - now();
		int s = sigtimedwait(&wanted, NULL, &(struct timespec){0, (long)(left * 1e6)});
		if (s == SIGRTMIN && marks < MARKS)
			at[marks][0] = shown, at[marks++][1] = late;
		if (s == SIGTERM)
			over = true; /* marks that came earlier are told later */
		if (s > 0 || errno == EINTR)
			continue;
		if (over)
			break;
		uint64_t x = 88172645463325252ull + shown; /* one to two milliseconds, as a desktop needs for a picture */
		for (int i = 0; i < 900000; i++)
			x ^= x << 13, x ^= x >> 7, x ^= x << 17;
		keep = x;
		double beyond = now() - next;
		shown++, late += beyond > each;
		next += each * (beyond > each ? 1 + (long)(beyond / each) : 1); /* what was missed is lost, the next one counts again */
	}
	printf("%ld %ld\n", shown, late);
	for (int i = 0; i < marks; i++)
		printf("%ld %ld\n", at[i][0], at[i][1]);
	return 0;
}
