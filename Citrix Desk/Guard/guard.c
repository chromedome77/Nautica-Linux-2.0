/* citrix-black-guard: removes the black screens of seamless Citrix sessions.
 *
 * In seamless mode the server sends each of its windows on its own. Two of them were never meant to be seen:
 *   "Search"           Windows 11's search overlay. It is see-through on the server, and the client paints it black,
 *                      over the whole screen and always on top.
 *   "Program Manager"  the server's empty desktop, as large as the screen.
 * This program hides both, and nothing else. A window is only hidden when it belongs to the Citrix client, covers a
 * screen and has one of these names. "Search" must also be black, because an app may have a window of that name.
 *
 * It also repairs what happens when the monitor goes away for a while, as when somebody switches to a text screen
 * (Ctrl+Alt+F5) and back. The client then sees a screen of 0 x 0, and afterwards it no longer agrees with the server on
 * where the windows are: they stay black, or show a piece of another window. Moving a window makes the client tell the
 * server its place again, so this program moves each of them by one point and back, once, when it is next seen.
 *
 * It sleeps in the kernel until the client's program file is opened, and is connected to the screen only while a
 * client runs. Titles of windows are private: they are compared, and never written to the log.
 *
 *   citrix-black-guard [path of wfica]
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include <xcb/randr.h>
#include <xcb/res.h>
#include <xcb/xcb.h>

#define CLIENTS 32
#define WINDOWS 256
#define SCREENS 16
#define ROWS 16            /* lines of the window that are looked at */
#define FIGHT 8            /* shown again this often within ten seconds: move it off the screen instead */

#define SETTLE 2500        /* ms after the monitor is back: the client and the server sort out the size of the screen first */
#define ASIDE 450          /* ms that a window stays one point aside, long enough for the client to take notice */
#define NEVER INT64_MAX

static const int LOOKS[] = {40, 120, 300, 700, 1500, 3000};      /* ms after a change: when to look whether it is black */
#define LAST ((int)(sizeof LOOKS / sizeof *LOOKS))

enum { OTHER, SEARCH, MANAGER };
struct client { pid_t pid; int fd; };
struct window { xcb_window_t id; int kind; bool shown, black, told, stubborn; int look; int64_t since, first; int again;
                bool lost; int64_t align; int x, y, aside; };            /* lining it up again after the monitor was away */
struct screen { int x, y, w, h; };

static struct client clients[CLIENTS]; static int client_count;
static struct window windows[WINDOWS]; static int window_count;
static struct screen screens[SCREENS]; static int screen_count;
static bool away; static int64_t back;                           /* the monitor is gone; since when it is there again */
static xcb_connection_t *c; static xcb_window_t root; static uint32_t owner_mask;
static xcb_atom_t NAME;
static char display[128], authority[PATH_MAX];

static int64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000LL + t.tv_nsec / 1000000; }

static void say(const char *form, ...) {
    va_list a; va_start(a, form); vprintf(form, a); va_end(a); putchar('\n'); fflush(stdout);
}

/* ---- the client's processes ---- */

static bool is_client(pid_t pid, const char *program) {
    char link[64], path[PATH_MAX]; snprintf(link, sizeof link, "/proc/%d/exe", pid);
    ssize_t n = readlink(link, path, sizeof path - 1); if (n <= 0) return false;
    path[n] = 0; char *gone = strstr(path, " (deleted)"); if (gone) *gone = 0;
    const char *name = strrchr(path, '/'); return name && !strcmp(name + 1, program);
}

static void surroundings(pid_t pid) {                            /* which screen does this client draw on? */
    char path[64]; snprintf(path, sizeof path, "/proc/%d/environ", pid);
    FILE *f = fopen(path, "re"); if (!f) return;
    char *line = NULL; size_t room = 0;
    while (getdelim(&line, &room, 0, f) > 0) {
        if (!strncmp(line, "DISPLAY=", 8)) snprintf(display, sizeof display, "%s", line + 8);
        if (!strncmp(line, "XAUTHORITY=", 11)) snprintf(authority, sizeof authority, "%s", line + 11);
    }
    free(line); fclose(f);
}

static void find_clients(const char *program) {
    DIR *d = opendir("/proc"); if (!d) return;
    struct dirent *e; uid_t me = getuid();
    while ((e = readdir(d)) && client_count < CLIENTS) {
        char *end; long pid = strtol(e->d_name, &end, 10); if (*end || pid <= 0) continue;
        struct stat s; if (fstatat(dirfd(d), e->d_name, &s, 0) || s.st_uid != me) continue;
        bool known = false; for (int i = 0; i < client_count; i++) known |= clients[i].pid == pid;
        if (known || !is_client(pid, program)) continue;
        int fd = syscall(SYS_pidfd_open, (pid_t)pid, 0); if (fd < 0) continue;
        fcntl(fd, F_SETFD, FD_CLOEXEC);
        clients[client_count++] = (struct client){pid, fd};
        if (!c) surroundings(pid);
    }
    closedir(d);
}

/* ---- the screen ---- */

static xcb_atom_t atom(const char *name) {
    xcb_intern_atom_reply_t *r = xcb_intern_atom_reply(c, xcb_intern_atom(c, 0, strlen(name), name), NULL);
    xcb_atom_t a = r ? r->atom : XCB_ATOM_NONE; free(r); return a;
}

static void read_screens(void) {
    screen_count = 0;
    xcb_randr_get_monitors_reply_t *r = xcb_randr_get_monitors_reply(c, xcb_randr_get_monitors(c, root, 1), NULL);
    if (r) for (xcb_randr_monitor_info_iterator_t i = xcb_randr_get_monitors_monitors_iterator(r); i.rem && screen_count < SCREENS; xcb_randr_monitor_info_next(&i))
        screens[screen_count++] = (struct screen){i.data->x, i.data->y, i.data->width, i.data->height};
    free(r);
    int usable = 0; for (int i = 0; i < screen_count; i++) usable += screens[i].w > 0 && screens[i].h > 0;
    if (!usable && !away) { away = true; say("the monitor is gone"); }
    else if (usable && away) {
        away = false; back = now();
        for (int i = 0; i < window_count; i++) { windows[i].lost = true; windows[i].aside = 0; windows[i].align = windows[i].shown ? back + SETTLE : NEVER; }
        say("the monitor is back: lining up the windows of Citrix again");
    }
}

static bool covers(int x, int y, int w, int h) {                 /* four fifths of a screen, or more */
    for (int i = 0; i < screen_count; i++) {
        struct screen s = screens[i];
        int64_t wide = (x + w < s.x + s.w ? x + w : s.x + s.w) - (x > s.x ? x : s.x), high = (y + h < s.y + s.h ? y + h : s.y + s.h) - (y > s.y ? y : s.y);
        if (wide > 0 && high > 0 && wide * high * 5 >= (int64_t)s.w * s.h * 4) return true;
    }
    return false;
}

static bool ours(xcb_window_t id) {                              /* does the window belong to one of the clients? */
    static xcb_window_t last[2]; static bool answer[2]; static int turn;
    xcb_window_t owner = id & ~owner_mask;
    if (!client_count) { last[0] = last[1] = 0; return false; }
    for (int i = 0; i < 2; i++) if (last[i] == owner) return answer[i];
    xcb_res_client_id_spec_t ask = {id, XCB_RES_CLIENT_ID_MASK_LOCAL_CLIENT_PID};
    xcb_res_query_client_ids_reply_t *r = xcb_res_query_client_ids_reply(c, xcb_res_query_client_ids(c, 1, &ask), NULL);
    bool yes = false;
    if (r) for (xcb_res_client_id_value_iterator_t i = xcb_res_query_client_ids_ids_iterator(r); i.rem; xcb_res_client_id_value_next(&i))
        if (xcb_res_client_id_value_value_length(i.data) > 0)
            for (int n = 0; n < client_count; n++) yes |= (pid_t)*xcb_res_client_id_value_value(i.data) == clients[n].pid;
    if (r) { turn ^= 1; last[turn] = owner; answer[turn] = yes; }
    free(r); return yes;
}
static void forget_owners(void) { int n = client_count; client_count = 0; ours(0); client_count = n; }

static int kind_of(xcb_window_t id) {
    xcb_atom_t names[2] = {NAME, XCB_ATOM_WM_NAME}; int kind = OTHER;
    for (int i = 0; i < 2; i++) {
        xcb_get_property_reply_t *r = xcb_get_property_reply(c, xcb_get_property(c, 0, id, names[i], XCB_ATOM_ANY, 0, 16), NULL);
        int n = r ? xcb_get_property_value_length(r) : 0; const char *t = r ? xcb_get_property_value(r) : NULL;
        while (n > 0 && !t[n - 1]) n--;
        if (n == 6 && !memcmp(t, "Search", 6)) kind = SEARCH;
        else if (n == 15 && !memcmp(t, "Program Manager", 15)) kind = MANAGER;
        free(r); if (n > 0) break;
    }
    return kind;
}

static int blackness(xcb_window_t id, int w, int h, int depth) { /* percent of the points that are pure black; -1: can't tell */
    if (depth != 24 && depth != 32) return -1;
    xcb_get_image_cookie_t asked[ROWS]; long black = 0, all = 0;
    for (int i = 0; i < ROWS; i++) asked[i] = xcb_get_image(c, XCB_IMAGE_FORMAT_Z_PIXMAP, id, 0, (int)((2L * i + 1) * h / (2 * ROWS)), w, 1, 0xffffff);
    for (int i = 0; i < ROWS; i++) {
        xcb_get_image_reply_t *r = xcb_get_image_reply(c, asked[i], NULL); if (!r) continue;
        const uint32_t *p = (const uint32_t *)xcb_get_image_data(r); int n = xcb_get_image_data_length(r) / 4;
        for (int k = 0; k < n; k += 8) { all++; black += !(p[k] & 0xffffff); }
        free(r);
    }
    return all ? (int)(100 * black / all) : -1;
}

static struct window *entry(xcb_window_t id, bool make) {
    for (int i = 0; i < window_count; i++) if (windows[i].id == id) return &windows[i];
    if (!make || window_count == WINDOWS) return NULL;
    windows[window_count] = (struct window){.id = id, .look = LAST, .align = NEVER}; return &windows[window_count++];
}
static void drop(xcb_window_t id) { for (int i = 0; i < window_count; i++) if (windows[i].id == id) { windows[i] = windows[--window_count]; return; } }

static void hide(struct window *w) {
    int64_t t = now(); const char *what = w->kind == SEARCH ? "the black Search overlay" : "the server's empty desktop";
    if (t - w->first > 10000) { w->first = t; w->again = 0; }
    if (w->stubborn || ++w->again > FIGHT) {
        uint32_t away[2] = {(uint32_t)-20000, (uint32_t)-20000};
        xcb_configure_window(c, w->id, XCB_CONFIG_WINDOW_X | XCB_CONFIG_WINDOW_Y, away);
        if (!w->stubborn) say("Citrix keeps showing %s: moved it off the screen", what);
        w->stubborn = true;
    } else {
        xcb_unmap_window(c, w->id); w->shown = false;
        /* the way a program withdraws a window itself, so that the desktop also takes it off its lists */
        xcb_unmap_notify_event_t e = {.response_type = XCB_UNMAP_NOTIFY, .event = root, .window = w->id};
        xcb_send_event(c, 0, root, XCB_EVENT_MASK_SUBSTRUCTURE_REDIRECT | XCB_EVENT_MASK_SUBSTRUCTURE_NOTIFY, (const char *)&e);
        say("hid %s", what);
    }
    w->look = LAST; xcb_flush(c);
}

static void look(struct window *w) {                             /* decide about one shown window */
    if (!w->shown || w->kind == OTHER) { w->look = LAST; return; }
    xcb_get_geometry_reply_t *g = xcb_get_geometry_reply(c, xcb_get_geometry(c, w->id), NULL);
    if (!g) { w->look = LAST; return; }
    bool large = covers(g->x, g->y, g->width, g->height);
    if (!large) w->look = LAST;
    else if (w->kind == MANAGER || w->black) { free(g); hide(w); return; }
    else {
        int black = blackness(w->id, g->width, g->height, g->depth);
        if (black >= 60) { w->black = true; free(g); hide(w); return; }
        if (w->look == LAST - 1 && !w->told) { w->told = true; say("left a large Search window alone: %d %% of it is black", black); }
    }
    free(g);
}

static void place(struct window *w, int x) {
    uint32_t to[2] = {(uint32_t)x, (uint32_t)w->y}; xcb_configure_window(c, w->id, XCB_CONFIG_WINDOW_X | XCB_CONFIG_WINDOW_Y, to); xcb_flush(c);
}

static void align(struct window *w) {                            /* one point aside, and a moment later back */
    w->align = NEVER; if (!w->lost || w->stubborn || w->kind != OTHER || away) return;
    xcb_get_geometry_reply_t *g = w->shown ? xcb_get_geometry_reply(c, xcb_get_geometry(c, w->id), NULL) : NULL;
    if (!g) { w->aside = 0; return; }                            /* minimized: when it is shown again */
    if (!w->aside) {
        if (g->width < 40 || g->height < 40) w->lost = false;    /* a helper window that nobody sees */
        else {
            w->x = g->x; w->y = g->y; w->aside = g->x > 0 ? -1 : 1; w->align = now() + ASIDE;
            place(w, w->x + w->aside);
        }
    } else {                                                     /* unless somebody has moved it in the meantime */
        if (g->x == w->x + w->aside && g->y == w->y) place(w, w->x);
        w->aside = 0; w->lost = false;
    }
    free(g);
}

static void begin(struct window *w) {
    w->since = now(); w->look = w->stubborn ? 1 : 0;             /* no race with a client that insists */
    if (!w->stubborn && (w->kind == MANAGER || w->black)) look(w);
}

static void meet(xcb_window_t id, bool shown) {                  /* a window of the client: remember it, follow its name */
    if (!ours(id)) return;
    struct window *w = entry(id, true); if (!w) return;
    uint32_t mask = XCB_EVENT_MASK_PROPERTY_CHANGE; xcb_change_window_attributes(c, id, XCB_CW_EVENT_MASK, &mask);
    w->kind = kind_of(id); w->shown = shown; if (shown) begin(w);
}

static void disconnect(void) { if (c) xcb_disconnect(c); c = NULL; window_count = 0; away = false; back = 0; display[0] = authority[0] = 0; }

static bool connect_screen(void) {
    if (display[0]) setenv("DISPLAY", display, 1);
    if (authority[0]) setenv("XAUTHORITY", authority, 1);
    if (!getenv("DISPLAY")) return false;
    int number; c = xcb_connect(NULL, &number);
    if (xcb_connection_has_error(c)) { xcb_disconnect(c); c = NULL; return false; }
    fcntl(xcb_get_file_descriptor(c), F_SETFD, FD_CLOEXEC);
    xcb_screen_iterator_t s = xcb_setup_roots_iterator(xcb_get_setup(c)); while (number-- > 0 && s.rem > 1) xcb_screen_next(&s);
    root = s.data->root; owner_mask = xcb_get_setup(c)->resource_id_mask; forget_owners();
    NAME = atom("_NET_WM_NAME");
    free(xcb_res_query_version_reply(c, xcb_res_query_version(c, 1, 2), NULL));
    free(xcb_randr_query_version_reply(c, xcb_randr_query_version(c, 1, 5), NULL));
    xcb_randr_select_input(c, root, XCB_RANDR_NOTIFY_MASK_SCREEN_CHANGE);
    uint32_t mask = XCB_EVENT_MASK_SUBSTRUCTURE_NOTIFY; xcb_change_window_attributes(c, root, XCB_CW_EVENT_MASK, &mask);
    read_screens();
    xcb_query_tree_reply_t *t = xcb_query_tree_reply(c, xcb_query_tree(c, root), NULL);
    if (t) for (int i = 0; i < xcb_query_tree_children_length(t); i++) {
        xcb_window_t id = xcb_query_tree_children(t)[i];
        xcb_get_window_attributes_reply_t *a = xcb_get_window_attributes_reply(c, xcb_get_window_attributes(c, id), NULL);
        if (a && !a->override_redirect) meet(id, a->map_state == XCB_MAP_STATE_VIEWABLE);
        free(a);
    }
    free(t); xcb_flush(c); say("a Citrix session is running: watching for black screens"); return true;
}

static void event(xcb_generic_event_t *e, int randr) {
    int type = e->response_type & 0x7f; struct window *w;
    if (type == XCB_CREATE_NOTIFY) { xcb_create_notify_event_t *n = (void *)e; if (n->parent == root && !n->override_redirect) meet(n->window, false); }
    else if (type == XCB_DESTROY_NOTIFY) drop(((xcb_destroy_notify_event_t *)e)->window);
    else if (type == XCB_UNMAP_NOTIFY) { if ((w = entry(((xcb_unmap_notify_event_t *)e)->window, false))) { w->shown = false; w->look = LAST; w->align = NEVER; w->aside = 0; } }
    else if (type == XCB_MAP_NOTIFY) {
        xcb_map_notify_event_t *n = (void *)e; if (n->override_redirect) return;
        if ((w = entry(n->window, false))) { if (!w->black) w->kind = kind_of(w->id); w->shown = true; begin(w);
            if (w->lost) { w->align = now() + ASIDE; if (w->align < back + SETTLE) w->align = back + SETTLE; } } else meet(n->window, true);
    } else if (type == XCB_CONFIGURE_NOTIFY) {                   /* may have grown to the size of the screen */
        if ((w = entry(((xcb_configure_notify_event_t *)e)->window, false)) && w->shown && w->kind != OTHER && w->look == LAST) begin(w);
    } else if (type == XCB_PROPERTY_NOTIFY) {
        xcb_property_notify_event_t *n = (void *)e;
        if ((n->atom == NAME || n->atom == XCB_ATOM_WM_NAME) && (w = entry(n->window, false))) {
            int before = w->kind; w->kind = kind_of(w->id);
            if (w->kind != before) { w->black = false; if (w->shown) begin(w); }
        }
    } else if (type == randr) read_screens();
}

int main(int count, char **words) {
    char path[PATH_MAX]; const char *home = getenv("HOME");
    if (count > 2 || (count == 2 && words[1][0] == '-')) { fprintf(stderr, "citrix-black-guard [path of wfica]\n"); return 2; }
    if (count == 2) snprintf(path, sizeof path, "%s", words[1]); else snprintf(path, sizeof path, "%s/ICAClient/linuxx64/wfica", home ? home : "");
    char *slash = strrchr(path, '/'); if (!slash) return 2;
    const char *program = slash + 1; *slash = 0;
    /* The folder is watched, and not the file, so that an update of Citrix doesn't end the watch. */
    int notes = inotify_init1(IN_CLOEXEC | IN_NONBLOCK);
    if (notes < 0 || inotify_add_watch(notes, path, IN_OPEN | IN_DELETE_SELF | IN_MOVE_SELF) < 0) { say("can't watch %s: %s", path, strerror(errno)); return 1; }
    int64_t search = now(), until = search + 1;                  /* a session may run already */
    for (;;) {
        struct pollfd p[2 + CLIENTS]; int n = 0; int64_t t = now(); int wait = -1;
        #define SOONER(when) do { int64_t left = (when) - t; if (left < 0) left = 0; if (wait < 0 || left < wait) wait = left; } while (0)
        if (search) SOONER(search);
        for (int i = 0; i < window_count; i++) if (windows[i].look < LAST) SOONER(windows[i].since + LOOKS[windows[i].look]);
        for (int i = 0; i < window_count; i++) if (windows[i].align != NEVER) SOONER(windows[i].align);
        p[n++] = (struct pollfd){.fd = notes, .events = POLLIN};
        p[n++] = (struct pollfd){.fd = c ? xcb_get_file_descriptor(c) : -1, .events = POLLIN};
        for (int i = 0; i < client_count; i++) p[n++] = (struct pollfd){.fd = clients[i].fd, .events = POLLIN};
        if (c) xcb_flush(c);
        if (poll(p, n, wait) < 0 && errno != EINTR) return 1;
        if (p[0].revents) {
            char buffer[8192] __attribute__((aligned(8))); ssize_t size;
            while ((size = read(notes, buffer, sizeof buffer)) > 0)
                for (char *at = buffer; at < buffer + size;) {
                    struct inotify_event *e = (void *)at; at += sizeof *e + e->len;
                    if (e->mask & (IN_DELETE_SELF | IN_MOVE_SELF | IN_IGNORED)) { say("Citrix was moved or removed"); return 1; }
                    if (e->len && !strcmp(e->name, program)) { if (!search) search = now(); until = now() + 1000; }
                }
        }
        bool gone = false;
        for (int i = client_count - 1; i >= 0; i--) if (p[2 + i].revents) { close(clients[i].fd); clients[i] = clients[--client_count]; gone = true; }
        if (gone && c) forget_owners();
        if (search && now() >= search) {                         /* the program file was opened: is there a new client? */
            int before = client_count; find_clients(program);
            if (client_count > before && c) {
                forget_owners();
                xcb_query_tree_reply_t *tree = xcb_query_tree_reply(c, xcb_query_tree(c, root), NULL);
                if (tree) for (int i = 0; i < xcb_query_tree_children_length(tree); i++) {
                    xcb_window_t id = xcb_query_tree_children(tree)[i]; if (entry(id, false) || !ours(id)) continue;
                    xcb_get_window_attributes_reply_t *a = xcb_get_window_attributes_reply(c, xcb_get_window_attributes(c, id), NULL);
                    if (a && !a->override_redirect) meet(id, a->map_state == XCB_MAP_STATE_VIEWABLE);
                    free(a);
                }
                free(tree);
            }
            if (client_count && !c) connect_screen();
            search = (now() < until || (client_count && !c && now() < until + 30000)) ? now() + 100 : 0;
        }
        if (c) {
            const xcb_query_extension_reply_t *x = xcb_get_extension_data(c, &xcb_randr_id); int randr = x && x->present ? x->first_event : -1;
            for (xcb_generic_event_t *e; (e = xcb_poll_for_event(c)); free(e)) event(e, randr);
            for (int i = 0; i < window_count; i++)
                if (windows[i].look < LAST && now() >= windows[i].since + LOOKS[windows[i].look]) { look(&windows[i]); if (windows[i].look < LAST) windows[i].look++; }
            for (int i = 0; i < window_count; i++) if (now() >= windows[i].align) align(&windows[i]);
            if (xcb_connection_has_error(c)) { disconnect(); if (client_count && !search) { search = now() + 500; until = now() + 5000; } }
            else if (!client_count) { say("the Citrix session has ended"); disconnect(); }
        }
    }
}
