/* System symbols by Apple's names. Each is a few filled or stroked paths in a box of 56 x 56. A name that has no drawing of
 * its own is put together, as Apple's are: folder.badge.plus, bell.slash, plus.circle.fill, key.square. */
#include <gtk/gtk.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>
#include "symbols.h"

typedef struct { char kind; double width; GArray *steps; } Part; /* kind: F filled, E even-odd, S a line; small letters cut out */
typedef struct { char letter; double p[6]; } Step;
struct pk_mark { GPtrArray *parts; struct pk_mark *badge, *inside; bool slash, inverted; double box[4]; };

static char *file;
static GHashTable *lines, *marks;

void pk_mark_file(const char *path) { file = g_strdup(path); }

static Part *read_part(const char *text) {
	Part *part = g_new0(Part, 1);
	part->kind = *text++;
	part->steps = g_array_new(FALSE, TRUE, sizeof(Step));
	char *end;
	if (g_ascii_toupper(part->kind) == 'S') {
		part->width = g_ascii_strtod(text, &end) / 100;
		text = end;
	}
	while (*text) {
		Step s = { *text++ };
		for (int n = 0; n < (s.letter == 'C' ? 6 : s.letter == 'Z' ? 0 : 2); n++) {
			s.p[n] = g_ascii_strtod(text, &end) / 100;
			text = end;
		}
		g_array_append_val(part->steps, s);
		while (*text == ' ')
			text++;
	}
	return part;
}

static const char *line_for(const char *name) {
	const char *found = g_hash_table_lookup(lines, name);
	for (int n = 0; found && *found == '=' && n < 4; n++)
		found = g_hash_table_lookup(lines, found + 1);
	return found && *found != '=' ? found : NULL;
}

static void load(void) {
	marks = g_hash_table_new(g_str_hash, g_str_equal);
	lines = g_hash_table_new(g_str_hash, g_str_equal);
	char *text = NULL; /* the table points into it, so it stays */
	if (!file || !g_file_get_contents(file, &text, NULL, NULL))
		return;
	for (char *line = text; line && *line;) {
		char *next = strchr(line, '\n'), *tab = strchr(line, '\t');
		if (next)
			*next++ = 0;
		if (tab && (!next || tab < next)) {
			*tab = 0;
			g_hash_table_insert(lines, line, tab + 1);
		}
		line = next;
	}
}

static void measure(struct pk_mark *m);
static struct pk_mark *plain(const char *name) {
	const char *line = line_for(name);
	if (!line)
		return NULL;
	struct pk_mark *m = g_new0(struct pk_mark, 1);
	m->parts = g_ptr_array_new();
	g_auto(GStrv) parts = g_strsplit(line, "\t", 0);
	for (char **p = parts; *p; p++)
		g_ptr_array_add(m->parts, read_part(*p));
	measure(m);
	return m;
}
static bool cut_end(char *name, const char *end) {
	if (!g_str_has_suffix(name, end) || strlen(name) == strlen(end))
		return false;
	name[strlen(name) - strlen(end)] = 0;
	return true;
}
static char *replaced(const char *name, const char *from, const char *to) {
	g_auto(GStrv) parts = g_strsplit(name, from, -1);
	return g_strjoinv(to, parts);
}

static struct pk_mark *make(const char *name, int depth) {
	struct pk_mark *m = plain(name);
	if (m || depth > 6)
		return m;
	/* Apple writes "and", "forward" and "questionmark" where the drawings have other words. */
	static const char *const words[][2] = { { ".and.", "." }, { "forward", "right" }, { "backward", "left" }, { "questionmark", "question" }, { "leading", "left" }, { "trailing", "right" }, { "square.and.", "square." }, { "mappin", "map.pin" }, { ".filled", ".fill" } };
	for (size_t n = 0; n < G_N_ELEMENTS(words); n++)
		if (strstr(name, words[n][0])) {
			g_autofree char *other = replaced(name, words[n][0], words[n][1]);
			if ((m = plain(other)))
				return m;
		}
	g_autofree char *base = g_strdup(name);
	char *badge = strstr(base, ".badge.");
	if (badge) {
		g_autofree char *mark = g_strdup(badge + 7);
		*badge = 0;
		if (cut_end(mark, ".fill") && !g_str_has_suffix(base, ".fill")) {
			char *filled = g_strconcat(base, ".fill", NULL);
			g_free(base);
			base = filled;
		}
		if (!(m = make(base, depth + 1)))
			return NULL;
		struct pk_mark *with = g_memdup2(m, sizeof *m);
		with->badge = make(mark, depth + 1);
		return with;
	}
	bool fill = cut_end(base, ".fill");
	if (cut_end(base, ".slash")) {
		if (fill) {
			char *filled = g_strconcat(base, ".fill", NULL);
			g_free(base);
			base = filled;
		}
		if (!(m = make(base, depth + 1)))
			return NULL;
		struct pk_mark *with = g_memdup2(m, sizeof *m);
		with->slash = true;
		return with;
	}
	static const char *const frames[] = { "circle", "square", "rectangle", "app", "shield", "hexagon", "diamond" };
	for (size_t n = 0; n < G_N_ELEMENTS(frames); n++) {
		g_autofree char *end = g_strconcat(".", frames[n], NULL), *frame = g_strconcat(frames[n], fill ? ".fill" : "", NULL), *inner = g_strdup(base);
		if (!cut_end(inner, end))
			continue;
		struct pk_mark *inside = make(inner, depth + 1), *around = plain(frame);
		if (inside && around) {
			struct pk_mark *with = g_memdup2(around, sizeof *around);
			with->inside = inside;
			with->inverted = fill;
			return with;
		}
		return inside;
	}
	if (fill)
		return make(base, depth + 1);
	char *dot = strrchr(base, '.');
	if (!dot)
		return NULL;
	*dot = 0;
	return make(base, depth + 1);
}

struct pk_mark *pk_mark_find(const char *name) {
	if (!lines)
		load();
	gpointer found;
	if (g_hash_table_lookup_extended(marks, name, NULL, &found))
		return found;
	struct pk_mark *m = make(name, 0);
	g_hash_table_insert(marks, g_strdup(name), m);
	return m;
}

static void trace(cairo_t *cr, Part *part) {
	cairo_new_path(cr);
	for (guint n = 0; n < part->steps->len; n++) {
		Step *s = &g_array_index(part->steps, Step, n);
		switch (s->letter) {
		case 'M': cairo_move_to(cr, s->p[0], s->p[1]); break;
		case 'L': cairo_line_to(cr, s->p[0], s->p[1]); break;
		case 'C': cairo_curve_to(cr, s->p[0], s->p[1], s->p[2], s->p[3], s->p[4], s->p[5]); break;
		default: cairo_close_path(cr);
		}
	}
}
static bool needs_layer(struct pk_mark *m) {
	if (m->badge || m->inside || m->slash)
		return true;
	for (guint n = 0; n < m->parts->len; n++)
		if (g_ascii_islower(((Part *)m->parts->pdata[n])->kind))
			return true;
	return false;
}
static void paint(struct pk_mark *m, cairo_t *cr, const double *c, bool cut) {
	for (guint n = 0; n < m->parts->len; n++) {
		Part *part = m->parts->pdata[n];
		bool hole = g_ascii_islower(part->kind);
		if (hole && cut)
			continue;
		cairo_set_operator(cr, hole || cut ? CAIRO_OPERATOR_DEST_OUT : CAIRO_OPERATOR_OVER);
		cairo_set_source_rgba(cr, c[0], c[1], c[2], hole || cut ? 1 : c[3]);
		trace(cr, part);
		if (g_ascii_toupper(part->kind) == 'S') {
			cairo_set_line_width(cr, part->width);
			cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
			cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
			cairo_stroke(cr);
		} else {
			cairo_set_fill_rule(cr, part->kind == 'E' ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING);
			cairo_fill(cr);
		}
	}
	cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
	if (m->inside) {
		cairo_save(cr);
		cairo_translate(cr, 28 - 28 * .56, 28 - 28 * .56);
		cairo_scale(cr, .56, .56);
		paint(m->inside, cr, c, m->inverted);
		cairo_restore(cr);
	}
	if (m->slash) {
		for (int pass = 0; pass < 2; pass++) {
			cairo_set_operator(cr, pass ? CAIRO_OPERATOR_OVER : CAIRO_OPERATOR_DEST_OUT);
			cairo_set_source_rgba(cr, c[0], c[1], c[2], pass ? c[3] : 1);
			cairo_set_line_width(cr, pass ? 4.2 : 12);
			cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
			cairo_move_to(cr, 6.5, 6.5);
			cairo_line_to(cr, 49.5, 49.5);
			cairo_stroke(cr);
		}
		cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
	}
	if (m->badge) {
		cairo_set_operator(cr, CAIRO_OPERATOR_DEST_OUT);
		cairo_new_path(cr);
		cairo_arc(cr, 44, 43, 14.5, 0, 2 * G_PI);
		cairo_fill(cr);
		cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
		cairo_save(cr);
		cairo_translate(cr, 44 - 28 * .42, 43 - 28 * .42);
		cairo_scale(cr, .42, .42);
		paint(m->badge, cr, c, false);
		cairo_restore(cr);
	}
}
void pk_mark_draw(struct pk_mark *m, cairo_t *cr, const double rgba[4]) {
	if (!needs_layer(m)) {
		paint(m, cr, rgba, false);
		return;
	}
	const double solid[4] = { rgba[0], rgba[1], rgba[2], 1 };
	cairo_save(cr);
	cairo_rectangle(cr, -4, -4, 66, 66);
	cairo_clip(cr);
	cairo_push_group(cr);
	paint(m, cr, solid, false);
	cairo_pop_group_to_source(cr);
	cairo_paint_with_alpha(cr, rgba[3]);
	cairo_restore(cr);
}

static void measure(struct pk_mark *m) {
	cairo_surface_t *none = cairo_recording_surface_create(CAIRO_CONTENT_ALPHA, NULL);
	cairo_t *cr = cairo_create(none);
	double all[4] = { 56, 56, 0, 0 };
	for (guint n = 0; n < m->parts->len; n++) {
		Part *part = m->parts->pdata[n];
		if (g_ascii_islower(part->kind))
			continue;
		double x, y, X, Y, half = part->kind == 'S' ? part->width / 2 : 0;
		trace(cr, part);
		cairo_path_extents(cr, &x, &y, &X, &Y);
		all[0] = MIN(all[0], x - half), all[1] = MIN(all[1], y - half), all[2] = MAX(all[2], X + half), all[3] = MAX(all[3], Y + half);
	}
	for (int n = 0; n < 4; n++)
		m->box[n] = CLAMP(all[n], 0, 56);
	cairo_destroy(cr);
	cairo_surface_destroy(none);
}
void pk_mark_bounds(struct pk_mark *m, double box[4]) {
	for (int n = 0; n < 4; n++)
		box[n] = m->box[n] / 56;
	if (m->badge)
		box[2] = 1, box[3] = MAX(box[3], .98);
}

static gboolean draw_widget(GtkWidget *widget, cairo_t *cr, struct pk_mark *m) {
	GdkRGBA c;
	GtkStyleContext *style = gtk_widget_get_style_context(widget);
	gtk_style_context_get_color(style, gtk_style_context_get_state(style), &c);
	double w = gtk_widget_get_allocated_width(widget), h = gtk_widget_get_allocated_height(widget), side = MIN(w, h);
	cairo_translate(cr, (w - side) / 2, (h - side) / 2);
	cairo_scale(cr, side / 56, side / 56);
	pk_mark_draw(m, cr, (double[]){ c.red, c.green, c.blue, c.alpha });
	return FALSE;
}
GtkWidget *pk_mark_widget(struct pk_mark *m, int side) {
	GtkWidget *area = gtk_drawing_area_new();
	gtk_widget_set_size_request(area, side, side);
	gtk_widget_set_valign(area, GTK_ALIGN_CENTER);
	g_signal_connect(area, "draw", G_CALLBACK(draw_widget), m);
	return area;
}
