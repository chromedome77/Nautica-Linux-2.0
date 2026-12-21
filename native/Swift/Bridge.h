#pragma once
#include <stdint.h>
#include <GLES3/gl3.h>
int connect_desktop(void);
int pixel_scale(void);
int wait_for_events(void);
void present(void);
void dirty(void);
void pixels_ready(void);
void leave(void);
void command(const char *s);
char *read_document(const char *name);
const char *clock_text(const char *format);
const char *graphics_card(void);
unsigned char *picture(int index, int *w, int *h, int thumbnail, int fd);
void second_clock(int enabled);
double frame_time(void);
void notify_wakeup(double deadline);
unsigned char *load_png(const char *name, int *w, int *h);
typedef struct {
    int width, height, left, top, advance;
    unsigned char *pixels;
} Glyph;
Glyph glyph(uint32_t scalar, int height, int face_index);

int shift_pressed(void);

void input_settings(int rate,int delay,int left,int natural);
int write_capture(const char *folder, const char *filename, const unsigned char *data, int w, int h);
