/* pacific-adaptive-guard: keeps one program from using up all memory, before the kernel has to choose a victim or the desktop stands still.
 *
 * It pauses the program that grows, and pacific-adaptive-tell asks what to do with it. A paused program loses nothing. Only when almost
 * nothing is left, one is ended. A part of the desktop is never touched: to end the window manager would end the whole session.
 * This program has to work when memory is short. So it is small, its memory is locked, and it asks for no more after its start.
 *
 * Shares of all memory:   LOW    it looks more often, and says which program grows
 *                         TIGHT  the program that grows is paused
 *                         OUT    the one that grows is ended, or else the largest */
#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define LOW 0.12
#define TIGHT 0.06
#define OUT 0.03
#define FILES 0.20 /* files in /tmp and the like, which lie in memory */
#define MOST 6000
#define KEPT 4     /* readings of each program, ten seconds apart */
#define MB (1024.0 * 1024.0)

struct program {
	int pid, group;
	unsigned long long began;
	char name[32];
	double memory, before[KEPT];
	int readings;
	bool desktop, seen, young, paused, spared; /* spared: the person let it continue. Then it is not paused again */
	double pausedAt;
};
static struct program programs[MOST];
static int count;
static double total, available, swapTotal, swapFree;
static char text[16384], tell[4200], journal[4200], live[4200], source[4200] = "/proc/meminfo";
static int only; /* for tests: nothing but this process group is looked at */
extern char **environ;

static double seconds(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int load(const char *path) {
	int f = open(path, O_RDONLY | O_CLOEXEC), n = 0, r;
	if (f < 0) return -1;
	while (n < (int)sizeof text - 1 && (r = read(f, text + n, sizeof text - 1 - n)) > 0) n += r;
	close(f);
	text[n] = 0;
	return n;
}
static double field(const char *name) { /* of /proc files with lines like "Name:  123 kB" */
	const char *p = text;
	size_t n = strlen(name);
	while (p && *p) {
		if (!strncmp(p, name, n) && p[n] == ':') return strtod(p + n + 1, NULL) * 1024;
		if ((p = strchr(p, '\n'))) p++;
	}
	return 0;
}
static bool memory(void) {
	if (load(source) <= 0) return false;
	total = field("MemTotal"); available = field("MemAvailable"); swapTotal = field("SwapTotal"); swapFree = field("SwapFree");
	return total > 0;
}

/* ---- which programs there are */
static bool part(const char *name) {
	static const char *const parts[] = {"labwc", "Xwayland", "gtklock", "swayidle", "swaylock", "systemd", "(sd-pam)", "dbus-daemon", "dbus-broker", "dbus-broker-lau",
		"pipewire", "pipewire-pulse", "wireplumber", "greetd", "gdm-session-wor", "gdm-wayland-ses", "gnome-shell", "gnome-session-b", "kwin_wayland", "plasmashell", "polkitd",
		"pacific-polkit-", "PacificMenuBrid", "PacificNative", "PacificLogin", "at-spi-bus-laun", "gnome-keyring-d", NULL};
	for (int i = 0; parts[i]; i++) if (!strcmp(name, parts[i])) return true;
	return !strncmp(name, "pacific-adaptiv", 15) || !strncmp(name, "xdg-", 4);
}
/* The desktop itself runs in the session's own group. Programs that it starts get a group each. */
static bool session(int pid) {
	char path[64];
	snprintf(path, sizeof path, "/proc/%d/cgroup", pid);
	return load(path) > 0 && strstr(text, "/session-") && !strstr(text, "app.slice");
}
/* A program in Python is known by its script, and Pacific's by the word after run.py. true if it is the desktop itself. */
static bool script(int pid, char *name, size_t size) {
	char path[64];
	snprintf(path, sizeof path, "/proc/%d/cmdline", pid);
	int n = load(path), word = 0;
	bool pacific = false;
	for (int i = 0; i < n; i += strlen(text + i) + 1, word++) {
		if (!word || text[i] == '-' || !text[i]) continue;
		const char *file = strrchr(text + i, '/');
		file = file ? file + 1 : text + i;
		if (!pacific && !strcmp(file, "run.py")) { pacific = strstr(text + i, "/pacific-shell/"); continue; }
		if (strstr(text + i, "/pacific-native/")) pacific = true;
		snprintf(name, size, "%s", file);
		break;
	}
	return pacific && session(pid);
}
static struct program *find(int pid, unsigned long long began) {
	for (int i = 0; i < count; i++) if (programs[i].pid == pid && programs[i].began == began) return &programs[i];
	return NULL;
}
static bool stopped(int pid) {
	char path[64];
	snprintf(path, sizeof path, "/proc/%d/stat", pid);
	char *p;
	return load(path) > 0 && (p = strrchr(text, ')')) && p[1] && p[2] == 'T';
}
/* keep: this reading is remembered, for the growth */
static void look(bool keep) {
	DIR *d = opendir("/proc");
	if (!d) return;
	for (int i = 0; i < count; i++) programs[i].seen = false;
	uid_t me = getuid();
	for (struct dirent *e; (e = readdir(d));) {
		if (!isdigit((unsigned char)*e->d_name)) continue;
		int pid = atoi(e->d_name), group = 0;
		char path[64], name[32] = "", *p, *q;
		unsigned long long began = 0;
		snprintf(path, sizeof path, "/proc/%d/stat", pid);
		if (load(path) <= 0 || !(p = strchr(text, '(')) || !(q = strrchr(text, ')'))) continue;
		*q = 0;
		snprintf(name, sizeof name, "%s", p + 1);
		if (sscanf(q + 2, "%*c %*d %d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %llu", &group, &began) != 2) continue;
		if (only && group != only) continue;
		snprintf(path, sizeof path, "/proc/%d/status", pid);
		if (load(path) <= 0 || !(p = strstr(text, "\nUid:")) || strtoul(p + 5, NULL, 10) != me) continue;
		double m = field("RssAnon") + field("RssShmem") + field("VmSwap");
		if (m <= 0) continue; /* a part of the kernel, or it is ending */
		struct program *x = find(pid, began);
		if (!x) {
			if (count == MOST) continue;
			x = &programs[count++];
			memset(x, 0, sizeof *x);
			x->pid = pid; x->began = began;
			struct timespec t;
			clock_gettime(CLOCK_BOOTTIME, &t);
			x->young = t.tv_sec - (double)began / sysconf(_SC_CLK_TCK) < 12;
			x->desktop = part(name);
			if (!strncmp(name, "python", 6)) x->desktop |= script(pid, name, sizeof name);
			snprintf(x->name, sizeof x->name, "%s", name);
			for (char *c = x->name; *c; c++) if ((unsigned char)*c < 32 || *c == '"' || *c == '\\') *c = ' ';
			/* If the kernel itself has to choose, then not the desktop. This value may be raised without rights, but not lowered. */
			snprintf(path, sizeof path, "/proc/%d/oom_score_adj", pid);
			if (!x->desktop && load(path) > 0 && atoi(text) < 100) {
				int f = open(path, O_WRONLY | O_CLOEXEC);
				if (f >= 0) { if (write(f, "100", 3) < 0) {} close(f); }
			}
		}
		x->group = group; x->seen = true; x->memory = m;
		if (keep) {
			memmove(x->before + 1, x->before, sizeof x->before - sizeof *x->before);
			x->before[0] = m;
			if (x->readings < KEPT) x->readings++;
		}
	}
	closedir(d);
	for (int i = 0; i < count;) if (programs[i].seen) i++; else programs[i] = programs[--count];
}
/* In the last half minute. A program that is younger grew by all that it has. */
static double growth(const struct program *p) { return p->memory - (p->readings == KEPT ? p->before[KEPT - 1] : p->young || !p->readings ? 0 : p->before[p->readings - 1]); }

/* ---- what is done with them */
static bool signals(const struct program *p, int number) {
	int f = syscall(SYS_pidfd_open, p->pid, 0);
	if (f < 0) return false;
	char path[64], *q;
	unsigned long long began = 0;
	snprintf(path, sizeof path, "/proc/%d/stat", p->pid);
	/* After this check the number can't belong to another program any more, because the pidfd is of this one */
	bool same = load(path) > 0 && (q = strrchr(text, ')')) && sscanf(q + 2, "%*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %llu", &began) == 1 && began == p->began;
	bool done = same && !syscall(SYS_pidfd_send_signal, f, number, NULL, 0);
	close(f);
	return done;
}
static void note(const char *what, const char *name, const char *detail) {
	char line[600];
	int f = open(journal, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
	int n = snprintf(line, sizeof line, "{\"time\":%ld,\"what\":\"%s\",\"id\":\"%s\",\"detail\":\"%s\"}\n", (long)time(NULL), what, name, detail);
	if (f >= 0) { if (n > 0 && write(f, line, n) < 0) {} close(f); }
	printf("%s %s: %s\n", what, name, detail);
	fflush(stdout);
}
static void say(const char *kind, const struct program *p, double bytes, double more) {
	char pid[16], began[32], a[32], b[32];
	snprintf(pid, sizeof pid, "%d", p ? p->pid : 0); snprintf(began, sizeof began, "%llu", p ? p->began : 0);
	snprintf(a, sizeof a, "%.0f", bytes); snprintf(b, sizeof b, "%.0f", more);
	char *words[] = {tell, (char *)kind, (char *)(p ? p->name : "-"), pid, began, a, b, NULL};
	pid_t child;
	posix_spawn(&child, tell, NULL, NULL, words, environ);
}
static const char *amount(double b) { static char s[4][24]; static int n; n = (n + 1) % 4; if (b >= 1e9) snprintf(s[n], sizeof s[n], "%.1f GB", b / 1e9); else snprintf(s[n], sizeof s[n], "%.0f MB", b / 1e6); return s[n]; }

/* The program that grew most, with all of its process group if the growth is spread over it, as with a compiler. NULL if none stands out. */
static struct program *grower(bool *whole, double *grew) {
	struct program *best = NULL;
	double most = 0;
	*whole = false;
	for (int i = 0; i < count; i++) {
		struct program *p = &programs[i];
		if (p->desktop || p->paused || p->spared) continue;
		double g = growth(p), all = 0;
		bool may = true;
		if (g < 32 * MB) continue;
		for (int k = 0; k < count; k++) if (programs[k].group == p->group) { all += growth(&programs[k]) > 0 ? growth(&programs[k]) : 0; may &= !programs[k].desktop; }
		bool spread = may && g < all * 0.6;
		double v = spread ? all : g;
		if (v > most || (v == most && best && g > growth(best))) { most = v; best = p; *whole = spread; }
	}
	*grew = most;
	double enough = 0.02 * total;
	return best && most >= enough ? best : NULL;
}
static struct program *largest(void) {
	struct program *best = NULL;
	for (int i = 0; i < count; i++) if (!programs[i].desktop && (!best || programs[i].memory > best->memory)) best = &programs[i];
	return best && best->memory >= 0.03 * total ? best : NULL;
}
static void state(const char *level) {
	char new[4300], line[700];
	snprintf(new, sizeof new, "%s.new", live);
	int f = open(new, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600), n = snprintf(line, sizeof line, "{\"time\":%ld,\"level\":\"%s\",\"available\":%.0f,\"total\":%.0f,\"watched\":%d,\"paused\":[", (long)time(NULL), level, available, total, count);
	bool first = true;
	for (int i = 0; i < count && n < 600; i++) if (programs[i].paused) { n += snprintf(line + n, sizeof line - n, "%s\"%s\"", first ? "" : ",", programs[i].name); first = false; }
	n += snprintf(line + n, sizeof line - n, "]}");
	if (f >= 0) { bool good = write(f, line, n) == n; close(f); if (good) rename(new, live); }
}
static void act(int what, struct program *p, bool whole, double grew) { /* 1 pause, 2 end */
	char detail[200];
	double all = 0;
	int n = 0, group = p->group;
	for (int i = 0; i < count; i++) {
		struct program *x = &programs[i];
		if (x != p && !(whole && x->group == group && !x->desktop)) continue;
		if (signals(x, what == 1 ? SIGSTOP : SIGKILL)) { n++; all += x->memory; if (what == 1) { x->paused = true; x->pausedAt = seconds(); } }
	}
	if (!n) return;
	snprintf(detail, sizeof detail, "%s%s, %s more in half a minute. %s of %s were available", amount(all), n > 1 ? " in several processes" : "", amount(grew), amount(available), amount(total));
	note(what == 1 ? "paused" : "ended", p->name, detail);
	say(what == 1 ? "paused" : "ended", p, all, grew);
}

static void folder(char *out, size_t size, const char *own, const char *rest) {
	const char *test = getenv("PACIFIC_ADAPTIVE_HOME"), *base = getenv(own);
	if (test && *test == '/') snprintf(out, size, "%s%s", test, !strcmp(own, "HOME") ? "" : "/live");
	else snprintf(out, size, "%s%s", base && *base == '/' ? base : "/nowhere", rest);
}
int main(void) {
	char base[4000];
	ssize_t n = readlink("/proc/self/exe", tell, sizeof tell - 40);
	if (n <= 0) return 1;
	tell[n] = 0;
	*strrchr(tell, '/') = 0;
	strcat(tell, "/pacific-adaptive-tell");
	folder(base, sizeof base, "HOME", "/.local/state/pacific-adaptive");
	snprintf(journal, sizeof journal, "%s/journal.jsonl", base);
	folder(base, sizeof base, "XDG_RUNTIME_DIR", "/pacific-adaptive");
	mkdir(base, 0700);
	snprintf(live, sizeof live, "%s/guard.json", base);
	double step = 10;
	const char *w = getenv("PACIFIC_GUARD_ONLY");
	if (w && atoi(w) > 1) { /* tests bring their own figures, and only their own programs are in danger */
		only = atoi(w);
		if ((w = getenv("PACIFIC_GUARD_MEMORY"))) snprintf(source, sizeof source, "%s", w);
		step = 1;
	}
	signal(SIGCHLD, SIG_IGN);
	bool locked = !mlockall(MCL_CURRENT | MCL_FUTURE);
	if (!memory()) { fprintf(stderr, "%s can't be read.\n", source); return 1; }
	/* The kernel wakes it when programs have to wait for memory */
	int alarm = only ? -1 : open("/proc/pressure/memory", O_RDWR | O_NONBLOCK | O_CLOEXEC);
	if (alarm >= 0 && write(alarm, "some 200000 2000000", 20) < 0) { close(alarm); alarm = -1; }
	printf("Watching %s of memory.%s%s\n", amount(total), locked ? "" : " Its own memory could not be locked.", alarm < 0 ? " The kernel gives no alarm." : "");
	fflush(stdout);
	double nextLook = 0, nextFiles = 60, start = seconds(), toldLow = -1e9, toldFiles = -1e9, lastEnd = -1e9;
	for (;;) {
		double t = seconds();
		if (!memory()) return 1;
		double left = available / total;
		const char *level = left < OUT ? "out" : left < TIGHT ? "tight" : left < LOW ? "low" : "calm";
		if (t >= nextLook) {
			look(true);
			nextLook = t + step;
			for (int i = 0; i < count; i++) if (programs[i].paused && t - programs[i].pausedAt > 1 && !stopped(programs[i].pid)) { programs[i].paused = false; programs[i].spared = true; note("continued", programs[i].name, "It runs again."); }
			state(level);
		} else if (left < LOW) look(false);
		if (left < LOW) {
			bool whole;
			double grew;
			struct program *p = grower(&whole, &grew);
			if (left < OUT && t - lastEnd > 1.5) { /* what was ended needs a moment to give its memory back */
				if (!p) { /* those that are paused or were spared come next */
					for (int i = 0; i < count; i++) if (!programs[i].desktop && (programs[i].paused || programs[i].spared) && (!p || programs[i].memory > p->memory)) p = &programs[i];
					if (!p || p->memory < 0.03 * total) p = largest();
					whole = false; grew = p ? growth(p) : 0;
				}
				if (p) { act(2, p, whole, grew); lastEnd = t; state("out"); }
			} else if (left < TIGHT && left >= OUT && p) { act(1, p, whole, grew); state("tight"); }
			else if (left >= TIGHT && t - toldLow > 600) {
				toldLow = t;
				struct program *big = p ? p : largest();
				if (big) { char d[120]; snprintf(d, sizeof d, "%s, %s more in half a minute. %s are available", amount(big->memory), amount(grew), amount(available)); note("low", big->name, d); say("low", big, big->memory, p ? grew : 0); }
			}
		}
		if (t - start >= nextFiles && !only) {
			nextFiles = t - start + 300;
			struct statvfs v;
			double used = 0;
			if (!statvfs("/tmp", &v)) used = (double)(v.f_blocks - v.f_bfree) * v.f_frsize;
			if (load("/proc/self/mounts") > 0 && strstr(text, " /tmp tmpfs ") && used > FILES * total && t - toldFiles > 12 * 3600) {
				toldFiles = t;
				char d[80]; snprintf(d, sizeof d, "%s of memory", amount(used)); note("files", "/tmp", d); say("files", NULL, used, 0);
			}
		}
		/* A program can fill about 12 GB in a second. So the more is left, the longer it may sleep. */
		double wait = (available - LOW * total) / 12e9;
		wait = left < TIGHT ? 0.05 : wait < 0.1 ? 0.1 : wait > 2 ? 2 : wait;
		if (only && wait > 0.2) wait = 0.2;
		struct pollfd f = {.fd = alarm, .events = POLLPRI};
		if (alarm >= 0 && poll(&f, 1, wait * 1000) > 0) { if (f.revents & POLLERR) { close(alarm); alarm = -1; } else if (left >= LOW) usleep(100000); }
		else if (alarm < 0) usleep(wait * 1e6);
	}
}
