/* pacific-adaptive-tell: the notifications of the watchdog and the engine. It waits for the button and does what it says.
 *
 *     tell paused|ended|low|files|leak|review  NAME PID BEGAN BYTES MORE [ID]
 *
 * BEGAN is when the program began, in ticks since the start of the computer. A number that a new program got meanwhile is never signalled. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <gio/gio.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static GMainLoop *loop;
static GDBusConnection *bus;
static const char *kind, *name, *id = "";
static int pid;
static unsigned long long began;
static double bytes, more;
static guint32 number;

static char state(void) { /* 0 if this program is gone */
	char path[64], text[2048], *q, s = 0;
	unsigned long long b = 0;
	snprintf(path, sizeof path, "/proc/%d/stat", pid);
	int f = open(path, O_RDONLY | O_CLOEXEC);
	if (f < 0) return 0;
	ssize_t n = read(f, text, sizeof text - 1);
	close(f);
	if (n <= 0) return 0;
	text[n] = 0;
	if (!(q = strrchr(text, ')')) || sscanf(q + 2, "%c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %llu", &s, &b) != 2 || b != began) return 0;
	return s;
}
static int group(void) { char path[64], text[2048] = "", *q; int g = 0; snprintf(path, sizeof path, "/proc/%d/stat", pid); FILE *f = fopen(path, "re"); if (f) { if (fgets(text, sizeof text, f) && (q = strrchr(text, ')'))) sscanf(q + 2, "%*c %*d %d", &g); fclose(f); } return g; }
/* The programs that were paused together share a process group, and only those that stand still get the signal */
static void send(int number) {
	int g = group();
	GDir *d = g_dir_open("/proc", 0, NULL);
	int f = syscall(SYS_pidfd_open, pid, 0);
	if (f >= 0) { if (state()) syscall(SYS_pidfd_send_signal, f, number, NULL, 0); close(f); }
	for (const char *e; d && g > 1 && (e = g_dir_read_name(d));) {
		int other = atoi(e), keep = pid;
		if (other <= 1 || other == keep) continue;
		int h = syscall(SYS_pidfd_open, other, 0);
		if (h < 0) continue;
		char path[64], text[2048] = "", *q, s = 0;
		int og = 0;
		snprintf(path, sizeof path, "/proc/%d/stat", other);
		FILE *file = fopen(path, "re");
		if (file) { if (fgets(text, sizeof text, file) && (q = strrchr(text, ')'))) sscanf(q + 2, "%c %*d %d", &s, &og); fclose(file); }
		if (og == g && s == 'T') syscall(SYS_pidfd_send_signal, h, number, NULL, 0);
		close(h);
	}
	if (d) g_dir_close(d);
}
static char *amount(double b) { return b >= 1e9 ? g_strdup_printf("%.1f GB", b / 1e9) : g_strdup_printf("%.0f MB", b / 1e6); }
static const char *title(void) { return !strcmp(name, "labwc") ? "The window manager" : !strcmp(name, "shell") ? "The menu bar and Dock" : name; }

static void show(void) {
	g_autofree char *b = amount(bytes), *m = amount(more), *head = NULL, *body = NULL;
	const char *buttons[5] = {NULL};
	bool urgent = false;
	if (!strcmp(kind, "paused")) {
		head = g_strdup_printf("%s is paused", title());
		body = g_strdup_printf("It took %s more memory within half a minute and has %s now. Almost nothing was left. Nothing in it is lost. If it continues and memory runs out, it will be ended.", m, b);
		buttons[0] = "go"; buttons[1] = "Continue"; buttons[2] = "end"; buttons[3] = "End Program"; urgent = true;
	} else if (!strcmp(kind, "ended")) {
		head = g_strdup_printf("%s was ended", title());
		body = g_strdup_printf("It used %s, and the memory of this computer had run out. What wasn’t saved in it is lost.", b);
		urgent = true;
	} else if (!strcmp(kind, "low")) {
		head = g_strdup("Memory is getting low");
		body = more > 0 ? g_strdup_printf("%s is growing: %s more within half a minute, %s now.", title(), m, b) : g_strdup_printf("The largest program is %s with %s.", title(), b);
	} else if (!strcmp(kind, "files")) {
		head = g_strdup("Temporary files fill the memory");
		body = g_strdup_printf("The folder /tmp takes up %s of memory. A restart empties it.", b);
	} else if (!strcmp(kind, "leak")) {
		bool desktop = !strcmp(name, "labwc") || !strcmp(name, "shell");
		head = g_strdup_printf("Memory leak: %s", name);
		body = g_strdup_printf("%s has %s now, about %s more for each hour of use. %s frees it.", title(), b, m, desktop ? "Logging out" : "Quitting it");
		buttons[0] = "ask"; buttons[1] = "Ask Codex";
	} else {
		head = g_strdup_printf("Codex looked at %s", title());
		g_autofree char *path = g_strdup_printf("%s/%s.txt", id, name), *text = NULL;
		if (g_file_get_contents(path, &text, NULL, NULL)) { char *end = strchr(text, '\n'); if (end) *end = 0; g_utf8_validate(text, -1, (const char **)&end); *end = 0; }
		body = g_strdup(text && *text ? text : "The report is ready.");
		buttons[0] = "open"; buttons[1] = "Show";
	}
	GVariantBuilder actions, hints;
	g_variant_builder_init(&actions, G_VARIANT_TYPE("as")); g_variant_builder_init(&hints, G_VARIANT_TYPE("a{sv}"));
	for (int i = 0; buttons[i]; i++) g_variant_builder_add(&actions, "s", buttons[i]);
	g_variant_builder_add(&hints, "{sv}", "urgency", g_variant_new_byte(urgent ? 2 : 1));
	g_autoptr(GError) error = NULL;
	g_autoptr(GVariant) r = g_dbus_connection_call_sync(bus, "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify",
		g_variant_new("(susssasa{sv}i)", "Adaptive Engine", number, "utilities-system-monitor", head, body, &actions, &hints, -1), G_VARIANT_TYPE("(u)"), 0, 10000, NULL, &error);
	if (r) g_variant_get(r, "(u)", &number); else { fprintf(stderr, "%s\n", error->message); number = 0; }
	if (!buttons[0]) g_main_loop_quit(loop);
}
static void run(const char *const *words) { g_autoptr(GSubprocess) p = g_subprocess_newv(words, 0, NULL); if (p) g_subprocess_wait(p, NULL, NULL); }
static void pressed(GDBusConnection *c, const char *sender, const char *path, const char *interface, const char *sign, GVariant *v, void *data) {
	(void)c; (void)sender; (void)path; (void)interface; (void)sign; (void)data;
	guint32 n; const char *key;
	g_variant_get(v, "(u&s)", &n, &key);
	if (n != number || !number) return;
	if (!strcmp(key, "go")) send(SIGCONT);
	else if (!strcmp(key, "end")) send(SIGKILL); /* a paused program can't end in a polite way without growing again */
	else if (!strcmp(key, "ask")) { g_autofree char *unit = g_strdup_printf("pacific-adaptive-review@%s.service", id); run((const char *[]){"/usr/bin/systemctl", "--user", "start", "--no-block", unit, NULL}); }
	else if (!strcmp(key, "open")) { g_autofree char *file = g_strdup_printf("%s/%s.txt", id, name); run((const char *[]){"/usr/bin/xdg-open", file, NULL}); }
	else return;
	g_main_loop_quit(loop);
}
static gboolean again(void *data) { (void)data; if (state() == 'T') show(); else g_main_loop_quit(loop); return G_SOURCE_REMOVE; }
static void closed(GDBusConnection *c, const char *sender, const char *path, const char *interface, const char *sign, GVariant *v, void *data) {
	(void)c; (void)sender; (void)path; (void)interface; (void)sign; (void)data;
	guint32 n, why;
	g_variant_get(v, "(uu)", &n, &why);
	if (n != number || why == 1) return; /* 1: the banner went away by itself, but it still is in Notification Center */
	/* A paused program that nobody remembers would look broken, so the question comes again */
	if (!strcmp(kind, "paused")) { number = 0; g_timeout_add_seconds(60, again, NULL); } else g_timeout_add(500, (GSourceFunc)again, NULL);
}
static gboolean look(void *data) { /* once a second: the program may have ended, or somebody let it continue */
	(void)data;
	char s = state();
	if (s && (strcmp(kind, "paused") || s == 'T')) return G_SOURCE_CONTINUE;
	if (number) g_dbus_connection_call_sync(bus, "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "CloseNotification", g_variant_new("(u)", number), NULL, 0, 3000, NULL, NULL);
	g_main_loop_quit(loop);
	return G_SOURCE_REMOVE;
}
int main(int count, char **words) {
	if (count < 7) { fprintf(stderr, "It is started by the watchdog and the engine.\n"); return 2; }
	kind = words[1]; name = words[2]; pid = atoi(words[3]); began = strtoull(words[4], NULL, 10); bytes = atof(words[5]); more = atof(words[6]);
	if (count > 7) id = words[7];
	loop = g_main_loop_new(NULL, FALSE);
	g_autoptr(GError) error = NULL;
	for (int i = 0; i < 20 && !(bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error)); i++) { g_clear_error(&error); g_usleep(500000); }
	if (!bus) return 1;
	g_dbus_connection_signal_subscribe(bus, NULL, "org.freedesktop.Notifications", "ActionInvoked", NULL, NULL, 0, pressed, NULL, NULL);
	g_dbus_connection_signal_subscribe(bus, NULL, "org.freedesktop.Notifications", "NotificationClosed", NULL, NULL, 0, closed, NULL, NULL);
	if (pid > 1 && strcmp(kind, "ended")) g_timeout_add_seconds(1, look, NULL);
	g_timeout_add_seconds(12 * 3600, (GSourceFunc)(void (*)(void))g_main_loop_quit, loop);
	g_idle_add_once((GSourceOnceFunc)(void (*)(void))show, NULL);
	g_main_loop_run(loop);
	return 0;
}
