#pragma once
#include "FileNames.h"
#include <stdint.h>
int player_surface_open(void);
int player_surface_show(unsigned texture, uint32_t ticket);
#include <GLES3/gl3.h>
int connect_desktop(void);
int pixel_scale(void);
const char *shell_output(void);
uint32_t pointer_press_time(void);
int wait_for_events(void);
void probe_flush(void);
int scene_begin(void);
void scene_target(int,int,int,int);
void present(void);
int preview_start(int x,int y,int w,int h,int solid,int accent);
void preview_position(int x,int y);
void preview_end(void);
void preview_present(void);
void move_panel(void);
void panel_state(int minimize);
void dirty(void);
void prioritize_redraw(void);
void pixels_ready(void);
void leave(void);
void command(const char *s);
char *read_document(const char *name);
const char *clock_text(const char *format);
int32_t world_offset(int32_t city,int64_t now);
const char *graphics_card(void);
unsigned char *picture(int index, int *w, int *h, int thumbnail, int fd);
unsigned char *photo(const char *path, int limit, int *w, int *h);
void second_clock(int enabled);
double frame_time(void);
void notify_wakeup(double deadline);
void wake_at(double deadline);
void pulse_at(double deadline);
void pointer_shape(const char *name);
void pointer_style(const char *name);
int upload_frame(const char *path, int *w, int *h);
unsigned char *load_png(const char *name, int *w, int *h);
typedef struct {
    int width, height, left, top, advance;
    unsigned char *pixels;
} Glyph;
int interface_font(int family);
Glyph glyph(uint32_t scalar, int height, int face_index);
int emoji_index(const uint32_t *chars, int count);
Glyph emoji_glyph(int index, int height);

int shift_pressed(void);
unsigned arrow_chord(void);
void stop_key_repeat(void);

void input_settings(int rate,int delay,int left,int natural);
int write_png(const char *folder, const char *filename, const unsigned char *data, int w, int h, int bottom_up);

typedef struct {
    uint32_t chars[6];
    int foreground, background, bold, underline, width, font;
} TerminalCell;
// Every call is about the window chosen with terminal_select, or the one that was opened last.
enum { TERMINALS=32, TERMINAL_FDS=3+2*TERMINALS };
int terminal_open(int rows,int cols,const char *folder,const char *shell);
int terminal_select(int window);
int terminal_gnome(void);
// A window for one job at a time. Its end arrives as 100 and its exit status.
int terminal_blank(int rows,int cols);
int terminal_node(const char *request);
void terminal_node_stop(void);
// Hear of terminals that programs ask for. Each arrives as number -2, its text in terminal_news.
int terminal_hydra(void);
// What came with the end of a job or with such a request. Valid during that event.
const char *terminal_news(void);
int terminal_list_models(void);
const char *terminal_models(void);
void terminal_theme(int light,int paper,int ink,int accent);
int terminal_busy(void);
int terminal_click_label(int row,int col);
int terminal_continuation(int row);
const char *terminal_link(int row,int col);
const char *terminal_title(void);
const char *terminal_program(void);
const char *terminal_files(void);
void terminal_say(const char *text);
void terminal_clear(void);
void terminal_close(void);
int terminal_running(void);
void terminal_size(int rows, int cols);
int terminal_key(uint32_t symbol, uint32_t scalar, int modifiers);
int terminal_paste(const char *text);
int terminal_modifiers(void);
int terminal_scroll(int change);
int terminal_history(void);
int terminal_cursor(void);
TerminalCell terminal_cell(int row, int col);
int terminal_paper(void);
struct pollfd;
// Both take TERMINAL_FDS entries.
int terminal_watch(struct pollfd *fds,int timeout);
void terminal_dispatch(struct pollfd *fds);

int publish_controls(const void *bytes, long size, uint64_t frame);
int control_request(uint64_t frame);
void control_reply(int accepted);
int controls_active(void);
