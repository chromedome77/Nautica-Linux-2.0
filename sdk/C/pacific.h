/* pacific.h - PacificKit for programs that are not written in Python. Interface version 1.
 *
 * The rules that keep it stable: functions and fields are only ever added, at the end. A structure that can grow begins
 * with its own size. No GTK, cairo or Wayland type appears here, so what is behind it can change.
 * Everything runs on the main thread. Lengths are logical pixels from the top left. Text is UTF-8.
 */
#ifndef PACIFIC_H
#define PACIFIC_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define PK_VERSION 1
int32_t pk_version(void);

typedef struct pk_window pk_window;
typedef struct pk_context pk_context; /* valid only during a draw call */
typedef struct pk_text pk_text;
typedef struct pk_image pk_image;

/* ---- the application ---- */
bool pk_start(const char *identifier, const char *name); /* false without a display */
/* libdispatch's main queue, for a program that libdispatch is linked into: pk_start can't find it there by itself. Before pk_start. */
void pk_main_queue(int (*handle)(void), void (*drain)(void *));
void pk_run(void);
void pk_quit(void);
void pk_turn(void);
void pk_later(void (*call)(void *), void *data, double seconds); /* once, on the main thread */
/* Called before the program sleeps. Returns how many seconds it may sleep, or a negative number for any time. */
void pk_on_turn(double (*turn)(void));
void pk_open_url(const char *url);
void pk_sound_bell(void);

enum { PK_GLASS = 1, PK_LAYERS = 2 }; /* what this desktop can do; programs must work without either */
uint32_t pk_features(void);

bool pk_dark(void);
void pk_appearance(int32_t wanted); /* 0 as the desktop, 1 always light, 2 always dark, for the windows of this program */
void pk_on_appearance(void (*call)(void *), void *data);
/* "window", "pane", "text", "dim", "accent", "side", "menu", "line" and the other names in PacificKit's palette */
bool pk_color(const char *name, double rgba[4]);

/* ---- windows ---- */
enum { PK_TITLED = 1, PK_RESIZABLE = 2, PK_CLEAR = 4 /* no background */, PK_SCREEN = 8 /* covers the screen, above all, takes the keyboard */,
       PK_PANEL = 16 /* above other windows */, PK_QUIET = 32 /* never takes the keyboard */,
       PK_POPOVER = 128 /* shown with pk_popover_show only. With PK_QUIET it has no beak, takes neither keys nor clicks elsewhere,
                           and is as large as its pk_window_glass, which may change: for suggestions under a field */,
       PK_UNIFIED = 64 /* with PK_TITLED: no bar, the content goes to the top edge and the lights lie on it */ };
enum { PK_DOWN, PK_DRAG, PK_UP, PK_MOVE, PK_LEAVE };
enum { PK_SHIFT = 1, PK_CONTROL = 2, PK_OPTION = 4, PK_COMMAND = 8, PK_REPEAT = 16 /* the key is being held down */ };
enum { PK_ACTIVE = 1, PK_ZOOMED = 2, PK_FULL = 4, PK_VISIBLE = 8 };

typedef struct {
	size_t size;
	void (*draw)(void *owner, pk_context *cr, double width, double height);
	void (*pointer)(void *owner, int32_t phase, int32_t button, double x, double y, int32_t clicks, uint32_t modifiers);
	void (*scroll)(void *owner, double x, double y, double dx, double dy);
	bool (*key)(void *owner, uint32_t key, const char *text, uint32_t modifiers); /* true if it was used */
	bool (*should_close)(void *owner);
	void (*closed)(void *owner);  /* the window is gone after this */
	void (*changed)(void *owner); /* size or state */
	void (*control)(void *owner, int64_t control, int32_t event, double number, const char *text);
	/* Something is dragged over the content (phase 0: true if it may be dropped here), has left it (1), or was dropped (2: true if it was used).
	 * types are the MIME types on offer, one on each line; with phase 2 the one type that bytes has.
	 * Phase 3 only asks whether that type would be taken. With 0 and 3 bytes are the dragged files as soon as they are known, or NULL. */
	bool (*drop)(void *owner, int32_t phase, double x, double y, const char *types, const void *bytes, int64_t length);
	/* Two fingers on a touchpad: phase 0 begin, 1 change, 2 end. scale is 1 at the start, turn is in radians. */
	void (*pinch)(void *owner, int32_t phase, double x, double y, double scale, double turn);
} pk_window_events;

pk_window *pk_window_new(const char *title, double width, double height, uint32_t style, const pk_window_events *events, void *owner);
void pk_window_show(pk_window *);
void pk_window_hide(pk_window *);
void pk_window_close(pk_window *); /* closes without asking */
void pk_window_title(pk_window *, const char *title);
void pk_window_resizable(pk_window *, bool);
void pk_window_above(pk_window *, bool); /* above the program's other windows */
void pk_window_edited(pk_window *, bool edited); /* the dot in the red light */
void pk_window_resize(pk_window *, double width, double height);
void pk_window_minimum(pk_window *, double width, double height);
void pk_window_size(pk_window *, double *width, double *height); /* of the content */
void pk_window_minimize(pk_window *);
void pk_window_zoom(pk_window *);
void pk_window_full(pk_window *, bool full);
void pk_window_drag(pk_window *); /* move it with the pointer, from a PK_DOWN or a PK_DRAG */
void pk_window_lights(pk_window *, double x, double y); /* for PK_UNIFIED: their top left corner in the content */
void *pk_window_native(pk_window *); /* the GtkWindow */
uint32_t pk_window_state(pk_window *);
void pk_window_redraw(pk_window *);
bool pk_window_picture(pk_window *, const char *path); /* a PNG of the content */

/* ---- effects ---- */
/* Frosts what is behind this part of the content. One area in each window; a width of 0 ends it.
 * tint is drawn over it. Without PK_GLASS only the tint is drawn, and solid enough to read on. */
void pk_window_glass(pk_window *, double x, double y, double width, double height, double radius, const double tint[4]);
void pk_window_opacity(pk_window *, double opacity);
void pk_window_shadow(pk_window *, double radius, double down, double opacity); /* opacity 0 for none */
/* Calls on every frame until stopped, in time with the display. seconds is the time since the first one. */
void pk_window_animate(pk_window *, int64_t id, bool (*frame)(void *data, double seconds), void *data); /* return false to end */
void pk_window_stop(pk_window *, int64_t id);

typedef struct {
	size_t size;
	int64_t frames;
	double draw_mean, draw_worst;   /* milliseconds spent in drawing */
	double input_mean, input_worst; /* milliseconds from an input event to the finished picture */
	int64_t inputs;
	int64_t late;                   /* animation frames that took longer than one and a half refreshes */
	double draw_95, input_95;       /* 95 of 100 were faster */
	double draw_50, draw_99, input_50, input_99;
} pk_frame_stats;
bool pk_window_shortcut(pk_window *); /* while a key is told: whether a menu took it */
void pk_window_stats(pk_window *, pk_frame_stats *stats, bool reset);

/* ---- drawing ---- */
void pk_save(pk_context *);
void pk_restore(pk_context *);
void pk_alpha(pk_context *, double alpha); /* for everything up to the matching restore */
/* path: 7 numbers for each step: kind (0 move, 1 line, 2 quadratic, 3 cubic, 4 close) and three points */
void pk_clip(pk_context *, const double *path, int64_t steps);
void pk_clip_rect(pk_context *, double x, double y, double width, double height);
void pk_fill_rect(pk_context *, double x, double y, double width, double height, const double rgba[4]);
void pk_fill(pk_context *, const double *path, int64_t steps, const double rgba[4], bool even_odd);
void pk_stroke(pk_context *, const double *path, int64_t steps, double width, const double rgba[4]);
void pk_soft_shadow(pk_context *, double x, double y, double width, double height, double corner, double blur, const double rgba[4]);
/* A layer: what is drawn until pk_layer_end comes out as one picture, changed by its look. box is where it can draw. */
typedef struct {
	size_t size;
	double opacity;
	double blur;            /* the spread of the blur */
	bool recolour;
	double matrix[20];      /* for red, green, blue and alpha: four factors and what is added */
	int32_t blend;          /* 0 normal, 1 multiply, 2 screen, 3 overlay, 4 darken, 5 lighten, 6 colour dodge, 7 colour burn, 8 soft light, 9 hard light, 10 difference, 11 exclusion, 12 hue, 13 saturation, 14 colour, 15 luminosity, 16 source atop, 17 destination over, 18 destination out, 19 plus darker, 20 plus lighter */
	double shadow[3];       /* spread, right, down */
	double shadow_rgba[4];  /* alpha 0 for none */
	bool warped;
	double warp[9];         /* where a point goes, with perspective; rows */
} pk_layer_look;
void pk_layer(pk_context *, const double box[4]);
void pk_layer_end(pk_context *, const pk_layer_look *);
void pk_layer_mask(pk_context *); /* ends two layers, one right after the other: the first shows where the second drew */
bool pk_top_down(pk_context *); /* whether y grows downwards */
void pk_transform(pk_context *, double a, double b, double c, double d, double tx, double ty);

typedef struct {
	const char *text;
	const char *family; /* NULL for the system font */
	double size;
	int32_t weight;     /* 100 to 900 */
	int32_t design;     /* 0 default, 1 serif, 2 rounded, 3 monospaced, 4 default with digits of one width */
	bool italic, underline, strike;
	double spacing;     /* between letters */
	double rgba[4];
	double rise;        /* above the line */
	double back[4];     /* behind the letters */
	bool digits;        /* all of one width */
} pk_run_of_text;
typedef struct { double width, height, first_baseline, last_baseline; int32_t lines; } pk_text_size;
typedef struct { double width; /* negative for any */ int32_t lines; /* 0 for any */ int32_t truncation; /* 0 end, 1 start, 2 middle */
	double line_spacing, smallest; /* scale, 1 for fixed */ int32_t alignment; /* 0 left, 1 centre, 2 right */ } pk_text_layout;
pk_text *pk_text_new(const pk_run_of_text *runs, int64_t count);
void pk_text_free(pk_text *);
pk_text_size pk_text_measure(pk_text *, const pk_text_layout *);
/* the same along the path, as wide as line */
void pk_stroke_gradient(pk_context *, const double *path, int64_t steps, int32_t kind, const double at[4], const double *stops, int64_t count, double line);
/* four-cornered patches inside a path, or along it if line > 0: each has 4 points x, y around it, then their 4 colours */
void pk_shade_mesh(pk_context *, const double *path, int64_t steps, const double *patches, int64_t count, double line);
void *pk_fonts(int64_t *length); /* the names of the font families, a line each; release with pk_free */
int64_t pk_text_at(pk_text *, double x, double y, double box_width, const pk_text_layout *); /* the byte under a point, or -1 */
void pk_text_draw(pk_text *, pk_context *, double x, double y, double box_width, const pk_text_layout *);

pk_image *pk_image_file(const char *path);
pk_image *pk_image_data(const void *bytes, int64_t length);
pk_image *pk_image_symbol(const char *name, double size); /* a symbol in an SF Symbols name or an icon name; tint it when drawing */
void pk_image_free(pk_image *);
/* Pictures made here. A canvas is a pk_context of its own, for any drawing call; its picture can be taken at any time.
   Pixels are 4 bytes each: red, green, blue, alpha. premultiplied: the colours are already darkened by alpha. */
void pk_clear_rect(pk_context *, double x, double y, double width, double height); /* to nothing at all */
pk_context *pk_canvas(int32_t width, int32_t height, double scale); /* scale: pixels for a unit */
void pk_canvas_free(pk_context *);
pk_image *pk_canvas_image(pk_context *);
void pk_canvas_pixels(pk_context *, void *pixels, int64_t row, bool premultiplied, bool put); /* put: from pixels into the canvas */
pk_image *pk_image_pixels(const void *pixels, int32_t width, int32_t height, int64_t row, bool premultiplied);
void pk_image_read(pk_image *, void *pixels); /* width * height * 4 bytes, not premultiplied */
void *pk_image_encode(pk_image *, const char *type, double quality, int64_t *length); /* "png", "jpeg", "tiff"; release with pk_free */
pk_image *pk_image_part(pk_image *, int32_t x, int32_t y, int32_t width, int32_t height);
pk_image *pk_image_sized(pk_image *, int32_t width, int32_t height);
void pk_image_size(pk_image *, double *width, double *height);
void pk_antialias(pk_context *, bool);
void pk_image_hard(bool); /* for the next drawings: pixels keep hard edges when they grow */
void pk_image_draw(pk_image *, pk_context *, double x, double y, double width, double height, const double *tint /* or NULL */);

/* ---- controls ---- */
enum { PK_BUTTON, PK_CHECK, PK_FIELD, PK_SLIDER, PK_POPUP, PK_EDITOR, PK_SWITCH, PK_SECURE, PK_SEARCH, PK_FOREIGN /* a widget of yours */, PK_LABEL };
enum { PK_PRESSED, PK_TEXT, PK_SUBMIT, PK_NUMBER, PK_CHOSEN, PK_FOCUS, PK_HELD /* number 1 while a button is down */ };
typedef struct {
	size_t size;
	int64_t control; /* your own number for it; the same number is the same control */
	int32_t kind;
	double x, y, width, height;
	const char *title, *text, *placeholder;
	double value, least, most, step;
	bool on, enabled, prominent, destructive, plain;
	const char *const *items;
	int64_t count, chosen;
	const char *help;
	int32_t scale;      /* 0 regular, 1 small, 2 mini, 3 large */
	bool pulldown;      /* a button that opens a menu: an arrow follows its title */
	bool bordered;      /* an editor with a field's frame */
	const char *symbol; /* before the title of a button */
	double clip[4];     /* the part of the content it may show in: x, y, width, height. All 0 for everywhere */
	void *widget;       /* for PK_FOREIGN: a GtkWidget, which stays yours */
	double faded;       /* 0 as it is, 1 can't be seen */
	const char *accessibility_label, *accessibility_hint;
	bool accessibility_hidden;
} pk_control;
/* Give all controls that a window has between begin and end. Those that are missing are taken away. */
void pk_controls_begin(pk_window *);
void pk_controls_add(pk_window *, const pk_control *);
void pk_controls_end(pk_window *);
void pk_control_natural(int32_t kind, const char *title, double *width, double *height);
void pk_control_focus(pk_window *, int64_t control);
bool pk_window_edit(pk_window *, const char *what); /* "cut", "copy", "paste" or "select all", for the field that has the keyboard */

/* ---- menus ---- */
/* A menu in the menu bar. titles: "-" is a line. keys: "cmd+shift+n" or "". */
void pk_menu(const char *title, const char *const *titles, const char *const *keys, int64_t count, void (*chosen)(void *data, int64_t item), void *data);
void pk_menu_popup(pk_window *, const char *const *titles, int64_t count, void (*chosen)(void *data, int64_t item), void *data);
int32_t pk_ask(pk_window *, const char *title, const char *message, const char *const *buttons, int64_t count); /* the button, or -1 */

/* ---- several screens, other programs ---- */
int32_t pk_screens(void);
bool pk_screen(int32_t screen, double whole[4], double room[4], double *scale); /* x, y, width, height; room is without the bars. -1 is the main one */
void pk_on_screens(void (*call)(void *), void *data); /* one was connected, removed or changed */
void pk_window_screen(pk_window *, int32_t screen);   /* for PK_SCREEN and PK_PANEL, before pk_window_show */
/* Reads lines of text from an open file, such as 0 for the standard input. line is NULL once, at the end. */
void pk_on_lines(int32_t file, void (*call)(void *data, const char *line), void *data);

/* ---- more drawing ---- */
void pk_window_redraw_part(pk_window *, double x, double y, double width, double height);
double pk_window_scale(pk_window *); /* display pixels for each logical pixel */
void pk_fill_shade(pk_context *, const double *path, int64_t steps, double x, double y, const double from[4], double to_x, double to_y, const double to[4]);
/* A copy that fills width x height, cut at the edges if it must be. blur is in its pixels, 0 for none. */
pk_image *pk_image_filled(pk_image *, int32_t width, int32_t height, double blur);
void pk_text_shadow(pk_text *, double blur, double down, double opacity); /* for every later pk_text_draw of it */
/* Line ends and corners for every later pk_stroke up to the matching restore. 0 plain, 1 round, 2 square or cut. */
void pk_line_style(pk_context *, int32_t ends, int32_t corners);

/* A gradient. kind 0 along a line: from x, y, to x, y. kind 1 around a point: x, y, inner radius, outer radius.
 * stops has five numbers each: where from 0 to 1, red, green, blue, alpha. */
void pk_fill_gradient(pk_context *, const double *path, int64_t steps, int32_t kind, const double at[4], const double *stops, int64_t count, bool even_odd);
void pk_line_dash(pk_context *, const double *lengths, int64_t count, double phase); /* for later strokes, up to the matching restore */

/* ---- files and the clipboard ---- */
enum { PK_OPEN, PK_OPEN_FOLDER, PK_OPEN_BOTH, PK_SAVE, PK_SAVE_TYPED };
/* Asks for files. types: "png;jpg" or "" for all. The answer is one path on each line, NULL after Cancel. Free it with pk_free. */
char *pk_files(pk_window *, int32_t kind, const char *title, const char *button, const char *folder, const char *name, const char *types, bool several);
/* The clipboard. type is a MIME type such as text/plain, text/html or image/png. Free what pk_clip_get returns. */
void *pk_clip_get(const char *type, int64_t *length);
void pk_clip_clear(void);
void pk_clip_add(const char *type, const void *bytes, int64_t length); /* one more form of what was copied */
int64_t pk_clip_changes(void); /* grows with every change that this program saw */
void pk_free(void *);

/* ---- richer controls and menus ---- */
void pk_control_measure(const pk_control *, double *width, double *height); /* the size it wants, with its title, scale and looks */
typedef struct {
	size_t size;
	const char *title;  /* "-" is a line */
	const char *key;    /* "cmd+n" to show beside it, or NULL */
	const char *symbol; /* or NULL */
	int32_t depth;      /* items with a higher one than the item before are its submenu */
	bool enabled, on, destructive;
} pk_menu_item;
/* At x, y in the content, below something of that width, or at the pointer when x is negative. Items are numbered as given. */
void pk_menu_open(pk_window *, const pk_menu_item *items, int64_t count, double x, double y, double width, void (*chosen)(void *data, int64_t item), void (*closed)(void *data), void *data);
/* A menu in the menu bar whose items can change: the same title again replaces them. drop is called for data when they are gone. */
void pk_menu_set(const char *title, const pk_menu_item *items, int64_t count, void (*chosen)(void *data, int64_t item), void (*drop)(void *data), void *data);
/* Makes w a sheet or dialog of parent, which waits until w is closed. Before pk_window_show. */
void pk_window_child(pk_window *w, pk_window *parent);
/* Opens a PK_POPOVER window at a part of parent's content. edge: 0 below it, 1 above, 2 right, 3 left. A click elsewhere asks should_close and closes it. */
void pk_popover_show(pk_window *w, pk_window *parent, double x, double y, double width, double height, int32_t edge);
/* Starts to drag something to other windows, from a PK_DRAG: the same thing in several MIME types, the best first. picture goes with the pointer and may be NULL.
   With a scale above 0 it has so many pixels for a point and the pointer holds its point hot_x, hot_y. With 0 it is made small. */
bool pk_drag(pk_window *, const char *const *types, const void *const *bytes, const int64_t *lengths, int64_t count, pk_image *picture, double scale, double hot_x, double hot_y, void (*done)(void *data, bool taken), void *data);
void pk_window_help(pk_window *, const char *text); /* the tooltip of what the pointer is over, NULL for none */
void pk_image_bounds(pk_image *, double box[4]); /* left, top, right and bottom of what a symbol draws, as parts of its box */
void pk_window_cursor(pk_window *, const char *name); /* a CSS cursor name such as "pointer" or "col-resize", NULL for the arrow */

#ifdef __cplusplus
}
#endif
#endif
