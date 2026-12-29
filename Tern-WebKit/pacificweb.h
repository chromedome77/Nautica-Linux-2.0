/* pacificweb.h - web pages for Pacific apps, drawn by Chromium (CEF) on the graphics card.
 *
 * As in pacific.h: functions and fields are only ever added at the end, a structure that can grow begins with its own
 * size, and no type of GTK or Chromium appears here. Everything runs on the main thread, also every call back.
 * Text is UTF-8 and belongs to whoever gives it, unless it says otherwise. Colours are 0xRRGGBB.
 */
#ifndef PACIFICWEB_H
#define PACIFICWEB_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define PW_VERSION 1
typedef struct pw_page pw_page;
typedef struct pw_space pw_space;   /* where cookies and what sites store are kept */
typedef struct pw_answer pw_answer; /* a question that waits. Answer it once, then it is gone */

/* ---- the engine ---- */
typedef struct {
	size_t size;
	const char *folder;    /* for cookies and what sites store. NULL keeps nothing */
	const char *engine;    /* the folder of libcef.so, or NULL for the usual one */
	const char *helper;    /* the program for the engine's own processes, or NULL for the one beside this library */
	const char *agent;     /* what the browser calls itself, or NULL */
	const char *languages; /* "en-US,en", or NULL for the desktop's */
	bool quiet_keyring;    /* don't ask the keychain for a key. For tests */
} pw_options;
bool pw_can_navigate(const char *address); /* check before showing a local document */
bool pw_start(const pw_options *); /* needs a display. Does nothing the second time */
void pw_stop(void);                /* closes all pages and writes what is left. Before the program ends */
const char *pw_engine(void);       /* such as "Chromium 158.0.8127.108" */
void pw_dark(bool dark);           /* what pages are told about the desktop's look */

/* Another place for cookies. folder NULL: a private one, gone with its last page. */
pw_space *pw_space_new(const char *folder);
void pw_space_free(pw_space *);
enum { PW_COOKIES = 1, PW_CACHE = 2, PW_STORAGE = 4 };
/* space NULL is the usual one. Cookies of one site only with site, such as "example.com". */
void pw_space_clear(pw_space *, uint32_t what, const char *site, void (*done)(void *data), void *data);

/* Who pages take the browser for. 0 is what it was started as. script runs in every frame before the page's own. */
void pw_identity(int32_t number, const char *agent, const char *script);
/* Hosts whose requests are dropped, one on a line, with their subdomains. "example.com/ads" is only that part of it. A site may
 * still ask its own. NULL for none. */
void pw_block(const char *hosts);

/* ---- what a page tells ---- */
enum { PW_HERE, PW_TAB, PW_TAB_BEHIND, PW_WINDOW };   /* where something should open */
enum { PW_ALERT, PW_CONFIRM, PW_PROMPT, PW_LEAVE_PAGE };
enum { PW_OPEN_FILE, PW_OPEN_FILES, PW_OPEN_FOLDER, PW_SAVE_FILE };
enum { PW_CAMERA = 1, PW_MICROPHONE = 2, PW_LOCATION = 4, PW_NOTIFY = 8, PW_SCREEN = 16, PW_CLIPBOARD = 32, PW_DOWNLOADS = 64, PW_OTHER = 128 };
enum { PW_GOING, PW_DONE, PW_STOPPED, PW_FAILED, PW_PAUSED };
enum { PW_LINK = 1, PW_IMAGE = 2, PW_MEDIA = 4, PW_SELECTION = 8, PW_EDITABLE = 16, PW_FRAME = 32,
       PW_CAN_UNDO = 64, PW_CAN_REDO = 128, PW_CAN_CUT = 256, PW_CAN_COPY = 512, PW_CAN_PASTE = 1024 };
typedef struct {
	size_t size;
	uint32_t flags;
	double x, y;             /* in the page's widget */
	const char *link, *source, *text, *address, *frame, *misspelled;
	const char *guesses;     /* other spellings, one on a line */
} pw_menu;
typedef struct {
	size_t size;
	uint32_t number;
	int32_t state;
	const char *address, *path, *name, *type;
	int64_t done, total, speed; /* bytes; total 0 when nobody knows */
} pw_download;
typedef struct {
	size_t size;
	/* Title, address, progress or what can be done has changed. Read it with pw_page_text and pw_page_number. */
	void (*changed)(void *owner);
	/* A new document: started (0), its address is known (1), finished (2). */
	void (*loading)(void *owner, int32_t phase, const char *address);
	void (*failed)(void *owner, const char *address, int32_t code, const char *text);
	void (*crashed)(void *owner, const char *text);
	/* An encoded picture, or NULL when the site has none. */
	void (*icon)(void *owner, const void *png, int64_t length);
	/* The address of the link under the pointer, or "". */
	void (*hover)(void *owner, const char *address);
	/* The colour along the page's upper edge. -1 when it has several. */
	void (*edge)(void *owner, int32_t rgb);
	/* A link should open elsewhere. */
	void (*open)(void *owner, const char *address, int32_t where);
	/* The page opened a page of its own, which can talk to it. Take it with pw_page_take, or it is closed. width 0: no wish. */
	void (*opened)(void *owner, pw_page *page, int32_t where, double width, double height);
	/* A window that nobody asked for was not opened. */
	void (*popup)(void *owner, const char *address);
	/* An address for another program, such as mailto:. */
	void (*external)(void *owner, const char *address);
	void (*closed)(void *owner);
	void (*menu)(void *owner, const pw_menu *);
	void (*dialog)(void *owner, int32_t kind, const char *site, const char *text, const char *start, pw_answer *);
	/* types: ".png" or "image/png", one on a line */
	void (*files)(void *owner, int32_t kind, const char *title, const char *name, const char *types, pw_answer *);
	void (*permission)(void *owner, uint32_t what, const char *site, pw_answer *);
	void (*sign_in)(void *owner, const char *host, const char *realm, bool proxy, pw_answer *);
	/* The address couldn't be checked. Yes goes there all the same. */
	void (*certificate)(void *owner, const char *address, const char *text, pw_answer *);
	void (*download)(void *owner, const pw_download *);
	void (*full)(void *owner, bool full);
	void (*found)(void *owner, int32_t count, int32_t current, bool final);
	/* A script of the app, or the page through window.pacific.post, sent something. */
	void (*message)(void *owner, const char *name, const char *json, const char *site);
	void (*hangs)(void *owner, pw_answer *); /* yes ends it, no waits on */
} pw_events;

/* ---- pages ---- */
typedef struct {
	size_t size;
	const char *address;        /* where to begin, or NULL */
	pw_space *space;            /* NULL for the usual one */
	int32_t identity;
	const char *const *scripts; /* run in every page; the first letter is S for at its start or E for at its end, the second A for all frames or M for the main one */
	int64_t script_count;
	const char *messages;       /* names that a page itself may send to, one on a line. NULL: only scripts can send */
	double zoom;                /* 0 or 1 for the usual size */
	const char *downloads;      /* the folder for downloads. NULL: the desktop's */
	bool ask_downloads;         /* ask for each where to save it */
} pw_page_options;
pw_page *pw_page_new(const pw_page_options *, const pw_events *, void *owner);
void pw_page_take(pw_page *, const pw_events *, void *owner);
void pw_page_free(pw_page *);    /* closes it without asking */
void pw_page_close(pw_page *);   /* asks the page, then closed is called */
void *pw_page_widget(pw_page *); /* a GtkWidget, for pk_control.widget */
void pw_page_load(pw_page *, const char *address);
void pw_page_html(pw_page *, const char *html, const char *address);
/* what: "reload", "reload all", "stop", "back", "forward", "undo", "redo", "cut", "copy", "paste", "paste plain", "select all",
 * "delete", "print", "leave full screen", "focus", "unfocus" */
void pw_page_do(pw_page *, const char *what);
void pw_page_go(pw_page *, int32_t steps);
/* what: "title", "address", "history" (a line each: -1, its title, a tab, its address), "blocked" (hosts). Free it with pw_free. */
char *pw_page_text(pw_page *, const char *what);
/* what: "progress", "loading", "back", "forward", "zoom", "blocked", "secure" (1 checked, 0 open, -1 broken), "identity", "muted", "pictures" */
double pw_page_number(pw_page *, const char *what);
/* what: "zoom", "muted", "identity", "left corner", "right corner" (their radius, at the lower edge) */
void pw_page_set(pw_page *, const char *what, double number);
/* Runs JavaScript in the main frame. done gets the result as JSON, or what went wrong. */
void pw_page_run(pw_page *, const char *code, void (*done)(void *data, const char *json, const char *problem), void *data);
void pw_page_find(pw_page *, const char *text, bool forward, bool again, bool match_case); /* text NULL ends it */
/* A picture of what can be seen, as wide as width at most. Pixels are red, green, blue, alpha. NULL if there is none. */
void pw_page_picture(pw_page *, int32_t width, void (*done)(void *data, const void *pixels, int32_t width, int32_t height), void *data);
void pw_page_pdf(pw_page *, const char *path, void (*done)(void *data, bool ok), void *data);
void pw_page_save(pw_page *, const char *address); /* download it */
void pw_page_spelling(pw_page *, const char *word, bool learn); /* puts word in place of the wrong one, or learns it */
void pw_page_inspect(pw_page *, double x, double y); /* opens the inspector's window. x -1: nothing in particular */
void pw_download_do(uint32_t number, const char *what); /* "stop", "pause", "resume" */

void pw_answer_give(pw_answer *, bool yes, const char *text, const char *more); /* files: one path on a line. sign_in: name and password */
void pw_free(void *);
#ifdef __cplusplus
}
#endif
#endif
