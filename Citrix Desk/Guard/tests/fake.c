/* stands in for the Citrix client: opens the windows named on the command line, one per 700 ms: title|x|y|w|h|colour|above|again */
#include <gtk/gtk.h>
#include <stdlib.h>
#include <string.h>
static char **specs; static int left;
static gboolean paint(GtkWidget *w, cairo_t *c, gpointer colour) { GdkRGBA q; gdk_rgba_parse(&q, colour); gdk_cairo_set_source_rgba(c,&q); cairo_paint(c);
  if (strcmp(colour,"black")) { cairo_set_source_rgb(c,.2,.4,.8); cairo_rectangle(c,40,40,400,60); cairo_fill(c); } return FALSE; }
static gboolean state(GtkWidget *w, GdkEventWindowState *e, gpointer t) { if (e->changed_mask & GDK_WINDOW_STATE_ICONIFIED) { g_print("%s iconified=%d\n",(char*)t,!!(e->new_window_state&GDK_WINDOW_STATE_ICONIFIED)); } return FALSE; }
static gint64 up; static gboolean seen(GtkWidget *w, GdkEvent *e, gpointer t) { gint64 n=g_get_monotonic_time(); if (e->type==GDK_MAP) up=n; else g_print("%s was on the screen for %.1f ms\n",(char*)t,(n-up)/1000.); return FALSE; }
static gboolean again(gpointer w) { int n = GPOINTER_TO_INT(g_object_get_data(w,"n")); if (!n) return FALSE; g_object_set_data(w,"n",GINT_TO_POINTER(n-1)); gdk_window_hide(gtk_widget_get_window(w)); gdk_window_show(gtk_widget_get_window(w)); return TRUE; }
static gboolean next(gpointer u) { if (!left) return FALSE; left--; char **f = g_strsplit(*specs++,"|",8);
  GtkWidget *w = gtk_window_new(GTK_WINDOW_TOPLEVEL); gtk_window_set_title(GTK_WINDOW(w), "loading"); gtk_window_set_decorated(GTK_WINDOW(w), !strcmp(f[0],"Inbox"));
  gtk_widget_set_app_paintable(w,TRUE); gtk_window_set_default_size(GTK_WINDOW(w),atoi(f[3]),atoi(f[4])); gtk_window_move(GTK_WINDOW(w),atoi(f[1]),atoi(f[2]));
  if (atoi(f[6])) gtk_window_set_keep_above(GTK_WINDOW(w),TRUE);
  g_signal_connect(w,"map-event",G_CALLBACK(seen),f[0]); g_signal_connect(w,"unmap-event",G_CALLBACK(seen),f[0]); g_signal_connect(w,"draw",G_CALLBACK(paint),f[5]); g_signal_connect(w,"window-state-event",G_CALLBACK(state),f[0]); gtk_window_set_title(GTK_WINDOW(w), f[0]); gtk_widget_show_all(w);
  if (atoi(f[7])) { g_object_set_data(G_OBJECT(w),"n",GINT_TO_POINTER(atoi(f[7]))); g_timeout_add(300,again,w); } return left > 0; }
int main(int c, char **v) { gtk_init(&c,&v); setvbuf(stdout,NULL,_IOLBF,0); specs = v+1; left = c-1; next(0); g_timeout_add(700,next,0); gtk_main(); return 0; }
