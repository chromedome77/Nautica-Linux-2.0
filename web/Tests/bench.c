/* A window with a page in it that takes orders from its input and writes down what happens. The tests of the engine use it. */
#include "../engine/pacificweb.h"
#include <gtk/gtk.h>
#include <stdio.h>
#include <string.h>

static GtkWidget *window, *place, *field;
static pw_page *page, *pages[32];
static int count;
static pw_answer *waiting;
static void say(const char *what, const char *more) {
	g_autofree char *one = g_strescape(more ? more : "", NULL);
	printf("%s\t%s\n", what, one);
	fflush(stdout);
}
#define SAY(what, ...) do { g_autofree char *t = g_strdup_printf(__VA_ARGS__); say(what, t); } while (0)
static pw_events all(void);
static void changed(void *o) {
	g_autofree char *title = pw_page_text(page, "title"), *address = pw_page_text(page, "address");
	(void)o, (void)title, (void)address;
}
static void loading(void *o, int32_t phase, const char *a) { SAY("loading", "%d %s", phase, a); }
static void failed(void *o, const char *a, int32_t code, const char *t) { SAY("failed", "%d %s %s", code, a, t); }
static void crashed(void *o, const char *t) { say("crashed", t); }
static void icon(void *o, const void *png, int64_t length) { SAY("icon", "%lld", (long long)length); }
static void hover(void *o, const char *a) { say("hover", a); }
static void edge(void *o, int32_t rgb) { SAY("edge", "%06x", rgb); }
static void open_(void *o, const char *a, int32_t where) { SAY("open", "%d %s", where, a); }
static void show(pw_page *p) {
	if (page)
		gtk_container_remove(GTK_CONTAINER(place), pw_page_widget(page));
	page = p;
	gtk_container_add(GTK_CONTAINER(place), pw_page_widget(page));
	gtk_widget_show(pw_page_widget(page));
	gtk_widget_grab_focus(pw_page_widget(page));
}
static void opened(void *o, pw_page *p, int32_t where, double w, double h) {
	pw_events e = all();
	pw_page_take(p, &e, NULL);
	pages[count++] = p;
	SAY("opened", "%d %g %g as %d", where, w, h, count - 1);
}
static void popup(void *o, const char *a) { say("popup", a); }
static void external(void *o, const char *a) { say("external", a); }
static void closed(void *o) { say("closed", ""); }
static void menu(void *o, const pw_menu *m) { SAY("menu", "%u %g %g link=%s source=%s text=%s", m->flags, m->x, m->y, m->link, m->source, m->text); }
static void dialog(void *o, int32_t kind, const char *site, const char *text, const char *start, pw_answer *a) { SAY("dialog", "%d %s: %s [%s]", kind, site, text, start); waiting = a; }
static void files(void *o, int32_t kind, const char *title, const char *name, const char *types, pw_answer *a) { SAY("files", "%d %s %s %s", kind, title, name, types); waiting = a; }
static void permission(void *o, uint32_t what, const char *site, pw_answer *a) { SAY("permission", "%u %s", what, site); waiting = a; }
static void sign_in(void *o, const char *host, const char *realm, bool proxy, pw_answer *a) { SAY("sign_in", "%s %s %d", host, realm, proxy); waiting = a; }
static void certificate(void *o, const char *address, const char *text, pw_answer *a) { SAY("certificate", "%s %s", address, text); waiting = a; }
static void download(void *o, const pw_download *d) { SAY("download", "%u %d %s %lld/%lld %s", d->number, d->state, d->path, (long long)d->done, (long long)d->total, d->type); }
static void full(void *o, bool f) { say("full", f ? "1" : "0"); }
static void found(void *o, int32_t n, int32_t at, bool final) { SAY("found", "%d %d %d", n, at, final); }
static void message(void *o, const char *name, const char *json, const char *site) { SAY("message", "%s %s %s", name, site, json); }
static void hangs(void *o, pw_answer *a) { say("hangs", ""); waiting = a; }
static pw_events all(void) {
	pw_events e = { sizeof e, changed, loading, failed, crashed, icon, hover, edge, open_, opened, popup, external, closed, menu, dialog, files, permission, sign_in, certificate, download, full, found, message, hangs };
	return e;
}
static void ran(void *data, const char *json, const char *problem) { SAY("ran", "%s %s", problem ? "!" : "=", problem ? problem : json); }
static void pictured(void *data, const void *pixels, int32_t w, int32_t h) {
	if (pixels) {
		g_autoptr(GdkPixbuf) p = gdk_pixbuf_new_from_data(pixels, GDK_COLORSPACE_RGB, TRUE, 8, w, h, w * 4, NULL, NULL);
		gdk_pixbuf_save(p, data, "png", NULL, NULL);
	}
	SAY("picture", "%dx%d", w, h);
	g_free(data);
}
static void saved(void *data, bool ok) { say("pdf", ok ? "1" : "0"); }
static void cleared(void *data) { say("cleared", ""); }
static gboolean key(GtkWidget *w, GdkEventKey *e, gpointer none) {
	if (e->state & (GDK_SUPER_MASK | GDK_MOD4_MASK | GDK_CONTROL_MASK | GDK_MOD1_MASK) || e->keyval == GDK_KEY_Escape) /* the app's menus */
		SAY("app key", "%s%s", gdk_keyval_name(e->keyval), gtk_widget_has_focus(field) ? " field" : "");
	return FALSE;
}
static gboolean order(GIOChannel *in, GIOCondition c, gpointer none) {
	g_autofree char *line = NULL;
	if (g_io_channel_read_line(in, &line, NULL, NULL, NULL) != G_IO_STATUS_NORMAL) {
		gtk_main_quit();
		return FALSE;
	}
	g_strchomp(line);
	char *rest = strchr(line, ' ');
	if (rest)
		*rest++ = 0;
	else
		rest = line + strlen(line);
	if (!strcmp(line, "load")) pw_page_load(page, rest);
	else if (!strcmp(line, "html")) { g_autofree char *t = g_strcompress(rest); pw_page_html(page, t, NULL); }
	else if (!strcmp(line, "do")) pw_page_do(page, rest);
	else if (!strcmp(line, "go")) pw_page_go(page, atoi(rest));
	else if (!strcmp(line, "run")) pw_page_run(page, rest, ran, NULL);
	else if (!strcmp(line, "text")) { g_autofree char *t = pw_page_text(page, rest); say("text", t); }
	else if (!strcmp(line, "number")) SAY("number", "%g", pw_page_number(page, rest));
	else if (!strcmp(line, "set")) { char *n = strchr(rest, ' '); *n++ = 0; pw_page_set(page, rest, atof(n)); }
	else if (!strcmp(line, "find")) pw_page_find(page, rest, true, false, false);
	else if (!strcmp(line, "again")) pw_page_find(page, rest, true, true, false);
	else if (!strcmp(line, "picture")) pw_page_picture(page, 400, pictured, g_strdup(rest));
	else if (!strcmp(line, "pdf")) pw_page_pdf(page, rest, saved, NULL);
	else if (!strcmp(line, "save")) pw_page_save(page, rest);
	else if (!strcmp(line, "inspect")) pw_page_inspect(page, -1, -1);
	else if (!strcmp(line, "show")) show(pages[atoi(rest)]);
	else if (!strcmp(line, "free")) { int n = atoi(rest); pw_page_free(pages[n]); if (pages[n] == page) page = NULL; }
	else if (!strcmp(line, "close")) pw_page_close(page);
	else if (!strcmp(line, "new")) { pw_events e = all(); pw_page_options o = { sizeof o, rest }; pages[count++] = pw_page_new(&o, &e, NULL); SAY("made", "%d", count - 1); }
	else if (!strcmp(line, "private")) { pw_events e = all(); pw_page_options o = { sizeof o, rest, pw_space_new(NULL) }; pages[count++] = pw_page_new(&o, &e, NULL); SAY("made", "%d", count - 1); }
	else if (!strcmp(line, "clear")) pw_space_clear(NULL, PW_COOKIES | PW_CACHE | PW_STORAGE, *rest ? rest : NULL, cleared, NULL);
	else if (!strcmp(line, "block")) { g_autofree char *t = g_strcompress(rest); pw_block(t); }
	else if (!strcmp(line, "dark")) pw_dark(atoi(rest));
	else if (!strcmp(line, "field")) gtk_widget_grab_focus(field);
	else if (!strcmp(line, "yes") || !strcmp(line, "no")) { g_autofree char *t = g_strcompress(rest); if (waiting) pw_answer_give(waiting, *line == 'y', *t ? t : NULL, NULL); waiting = NULL; }
	else if (!strcmp(line, "quit")) gtk_main_quit();
	else say("?", line);
	return TRUE;
}
int main(int n, char **v) {
	gint64 began = g_get_monotonic_time();
	gtk_init(&n, &v);
	window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
	gtk_window_set_title(GTK_WINDOW(window), "PacificWeb bench");
	gtk_window_set_default_size(GTK_WINDOW(window), 1000, 700);
	GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
	field = gtk_entry_new();
	place = gtk_event_box_new();
	gtk_box_pack_start(GTK_BOX(box), field, FALSE, FALSE, 0);
	gtk_box_pack_start(GTK_BOX(box), place, TRUE, TRUE, 0);
	gtk_container_add(GTK_CONTAINER(window), box);
	g_signal_connect(window, "key-press-event", G_CALLBACK(key), NULL);
	g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
	pw_options o = { sizeof o };
	o.folder = g_getenv("BENCH_FOLDER"), o.agent = g_getenv("BENCH_AGENT"), o.quiet_keyring = true;
	if (!pw_start(&o))
		return 1;
	SAY("started", "%s after %.0f ms", pw_engine(), (g_get_monotonic_time() - began) / 1e3);
	pw_identity(0, o.agent, "Object.defineProperty(Navigator.prototype,'vendor',{get:()=>'Apple Computer, Inc.'});delete Navigator.prototype.userAgentData");
	pw_identity(1, "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0.1 Mobile/15E148 Safari/604.1", "Object.defineProperty(Navigator.prototype,'vendor',{get:()=>'Apple on iPhone'})");
	const char *scripts[] = { "SAwindow.early=1;post('early',{frame:self!==top,at:location.href})", "EMpost('late',document.title)" };
	pw_events e = all();
	pw_page_options p = { sizeof p, n > 1 ? v[1] : "about:blank" };
	p.scripts = scripts, p.script_count = 2, p.messages = "allowed", p.downloads = g_getenv("BENCH_DOWNLOADS");
	page = NULL;
	pages[count++] = pw_page_new(&p, &e, NULL);
	show(pages[0]);
	gtk_widget_show_all(window);
	GIOChannel *in = g_io_channel_unix_new(0);
	g_io_add_watch(in, G_IO_IN | G_IO_HUP, order, NULL);
	gtk_main();
	began = g_get_monotonic_time();
	pw_stop();
	SAY("stopped", "after %.0f ms", (g_get_monotonic_time() - began) / 1e3);
	return 0;
}
