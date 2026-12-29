/* The drawings behind system symbols: style/symbols.txt, and what is composed from them. */
#ifndef PACIFIC_SYMBOLS_H
#define PACIFIC_SYMBOLS_H
#include <cairo.h>
struct pk_mark;
void pk_mark_file(const char *path);                                        /* where symbols.txt is, before the first search */
struct pk_mark *pk_mark_find(const char *name);                             /* NULL if nothing fits. It is kept for good */
void pk_mark_draw(struct pk_mark *, cairo_t *, const double rgba[4]);       /* in a box of 56 x 56 */
void pk_mark_bounds(struct pk_mark *, double box[4]);
GtkWidget *pk_mark_widget(struct pk_mark *, int side);                      /* drawn in the text colour of the widget */
#endif
