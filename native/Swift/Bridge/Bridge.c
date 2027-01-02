// ABI glue for Wayland callbacks, EGL, FreeType and libpng. Swift owns drawing and input.
#define _GNU_SOURCE
#include <stdbool.h>
#include "Bridge.h"
#include <sys/inotify.h>
#include <sys/resource.h>
#include <sys/prctl.h>
#include "xdg-shell.h"
#include "presentation-time.h"
#include "xdg-foreign-unstable-v1.h"
#include "xdg-foreign-unstable-v2.h"
#include "xdg-dialog-v1.h"
#include <wayland-client.h>
#include <wayland-cursor.h>
#include <wayland-egl.h>
#include <EGL/egl.h>
#include <xkbcommon/xkbcommon.h>
#include <xkbcommon/xkbcommon-compose.h>
#include <hb.h>
#include <glib.h>
#include <linux/input-event-codes.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/eventfd.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <seccomp.h>
#include <png.h>
#include <math.h>
#include <malloc.h>
#include <turbojpeg.h>
#include "ImageColor.h"
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_SYNTHESIS_H
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

extern void input(int type, int a, int b);
static struct wl_display *display;
static struct wl_compositor *compositor;
static struct wl_subcompositor *subcompositor;
static struct xdg_wm_base *wm;
static struct zxdg_importer_v1 *importer1;
static struct zxdg_importer_v2 *importer2;
static struct xdg_wm_dialog_v1 *dialogs;
static const char *panel_parent;
static struct xdg_toplevel *panel_top;
static uint32_t panel_press;

static struct wl_surface *surface, *cursor_surface;
static struct wl_shm *shm;
static struct wl_seat *seat;
void move_panel(void) {
    if (panel_top && panel_press) xdg_toplevel_move(panel_top,seat,panel_press);
}
static int panel_maximized,panel_active;
void panel_state(int minimize) {
    if (!panel_top) return;
    if (minimize) xdg_toplevel_set_minimized(panel_top);
    else if (panel_maximized) xdg_toplevel_unset_maximized(panel_top);
    else xdg_toplevel_set_maximized(panel_top);
}
static struct wl_cursor *arrow;
static struct wl_egl_window *window;
static struct xkb_context *context;
static struct xkb_state *keys;
static struct xkb_compose_state *accents;
static EGLDisplay egl;
static EGLSurface framebuffer;
static FT_Library ft;
static FT_Face emoji, others[4];
static hb_font_t *emoji_shapes;
static FT_Face mono, mono_bold, regular, italic, medium, semibold, bold, boldItalic, heading;
static int seconds;
static int width=1280, height=720, changed=1, configured, closing, pending_frames;
static bool priority_frame;
static int pos_x, pos_y, last_minute=-1;

static int profile;
static int controls=-1, action_fd=-1, keyboard_here;
int controls_active(void) {return keyboard_here;}
static double event_time, motion_time;
static int primary;
static double milliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC,&now);
    return now.tv_sec*1000.0+now.tv_nsec*0.000001;
}
// A blocked event loop must also stop sending heartbeats. No redraw or blocking IPC.
static int monitoring;
static unsigned long generation;
static double next_beat;
static void heartbeat(double now) {
    if (now<next_beat) return;
    next_beat=now+1000;
    int fd=open("/run/health/request",O_WRONLY|O_CLOEXEC|O_NONBLOCK|O_NOFOLLOW);
    if (fd<0) return;
    char text[32];
    int len=snprintf(text,sizeof text,"beat %lu\x1e",generation);
    if (len>0 && (size_t)len<sizeof text) { ssize_t sent=write(fd,text,len); (void)sent; }
    close(fd);
}
static struct wp_presentation *feedback;
static double build_start,flush_start;
static uintptr_t frame_id;
static void clock_feedback(void *data,struct wp_presentation *p,uint32_t clock) {
    fprintf(stderr,"probe clock %u %d\n",clock,CLOCK_MONOTONIC);
}
static const struct wp_presentation_listener clock_events={clock_feedback};
static void sync_output(void *data,struct wp_presentation_feedback *f,struct wl_output *output) {}
static void visible(void *data,struct wp_presentation_feedback *f,uint32_t hi,uint32_t lo,uint32_t ns,
                    uint32_t refresh,uint32_t seqh,uint32_t seql,uint32_t flags) {
    fprintf(stderr,"probe visible %lu %.6f %u %u %u\n",(unsigned long)data, (hi*4294967296.0+lo)*1000.0+ns/1e6, refresh,seql,flags);
    wp_presentation_feedback_destroy(f);
}
static void discarded(void *data,struct wp_presentation_feedback *f) {
    fprintf(stderr,"probe discarded %lu\n",(unsigned long)data);
    wp_presentation_feedback_destroy(f);
}
static const struct wp_presentation_feedback_listener timestamps={sync_output,visible,discarded};
void probe_flush(void) {
    if(profile && motion_time) flush_start=milliseconds();
}

void leave(void) { closing=1; }
void dirty(void) { changed=1; }
void prioritize_redraw(void) {
    priority_frame=true;
    dirty();
}
static int ready_fd=-1;
void pixels_ready(void) {
    while (eventfd_write(ready_fd,1)<0 && errno==EINTR) {}
}
void command(const char *s) { puts(s); fflush(stdout); }
void second_clock(int enabled) { seconds=enabled; }
double frame_time(void) { return milliseconds()/1000.; }
const char *graphics_card(void) { return (const char *)glGetString(GL_RENDERER); }
// Read the installed zone rules without changing the session's local time zone.
int32_t world_offset(int32_t city,int64_t now) {
    static const char *names[]={"America/Los_Angeles","Asia/Tokyo","Australia/Sydney","Europe/Paris"};
    static GTimeZone *zones[G_N_ELEMENTS(names)];
    if ((unsigned)city>=G_N_ELEMENTS(names)) return INT32_MIN;
    if (!zones[city]) zones[city]=g_time_zone_new_identifier(names[city]);
    if (!zones[city]) return INT32_MIN;
    int n=g_time_zone_find_interval(zones[city],G_TIME_TYPE_UNIVERSAL,now);
    return n<0 ? INT32_MIN:g_time_zone_get_offset(zones[city],n);
}
const char *clock_text(const char *format) {
    static char label[96];
    time_t now=time(NULL);
    strftime(label,sizeof label,format,localtime(&now));
    return label;
}
static void ping(void *d, struct xdg_wm_base *base, uint32_t serial) {
    xdg_wm_base_pong(base,serial);
}
static const struct xdg_wm_base_listener wm_events={.ping=ping};
struct connector {
    struct wl_output *output;
    uint32_t id;
    bool entered;
    char name[64];
};
static struct connector connectors[32];
static void geometry(void *d,struct wl_output *o,int x,int y,int w,int h,int sub,const char *make,const char *model,int t) {}
static void mode(void *d,struct wl_output *o,unsigned flags,int w,int h,int rate) {}
static void done_output(void *d,struct wl_output *o) {}
static void scale_output(void *d,struct wl_output *o,int factor) {}
static void description(void *d,struct wl_output *o,const char *s) {}
static void connector_name(void *d,struct wl_output *o,const char *name) {
    struct connector *c=d;
    if (strlen(name)<sizeof c->name && strspn(name,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")==strlen(name))
        strcpy(c->name,name);
}
static const struct wl_output_listener output_events={geometry,mode,done_output,scale_output,connector_name,description};
static void output_event(void *d,struct wl_surface *s,struct wl_output *o) {
    for(int i=0;i<32;i++) if(connectors[i].output==o) connectors[i].entered=true;
}
static void leave_output(void *d,struct wl_surface *s,struct wl_output *o) {
    for(int i=0;i<32;i++) if(connectors[i].output==o) connectors[i].entered=false;
}
const char *shell_output(void) {
    const char *found=NULL;
    for(int i=0;i<32;i++) if(connectors[i].entered) {
        if(found) return "";
        found=connectors[i].name;
    }
    return found ? found:"";
}
static void registry_add(void *d, struct wl_registry *registry, uint32_t name,
                         const char *type, uint32_t version) {
    #define BIND(t,object,v) if (!strcmp(type,t##_interface.name)) \
        object=wl_registry_bind(registry,name,&t##_interface,version<v?version:v)
    BIND(wl_compositor,compositor,6);
    BIND(wl_subcompositor,subcompositor,1);
    if (profile && !strcmp(type,wp_presentation_interface.name)) {
        feedback=wl_registry_bind(registry,name,&wp_presentation_interface,1);
        wp_presentation_add_listener(feedback,&clock_events,NULL);
    }
    if (version>=4 && !strcmp(type,wl_output_interface.name)) {
        for(int i=0;i<32;i++) if(!connectors[i].output) {
            struct connector *c=&connectors[i];
            c->id=name;
            c->output=wl_registry_bind(registry,name,&wl_output_interface,4);
            wl_output_add_listener(c->output,&output_events,c);
            break;
        }
    }
    BIND(wl_shm,shm,1);
    BIND(wl_seat,seat,4);
    BIND(xdg_wm_base,wm,1);
    if (panel_parent) {
        BIND(zxdg_importer_v1,importer1,1);
        BIND(zxdg_importer_v2,importer2,1);
        BIND(xdg_wm_dialog_v1,dialogs,1);
    }
}
static void removed(void *d, struct wl_registry *r, uint32_t n) {
    for(int i=0;i<32;i++) if(connectors[i].output && connectors[i].id==n) {
        wl_output_release(connectors[i].output);
        connectors[i]=(struct connector){0};
    }
}
static const struct wl_registry_listener globals={registry_add,removed};
// Input, xdg_toplevel configure and Swift layout use surface coordinates.
// Only the EGL buffer and glyph rasterization use physical pixels.
static int scale=1;
int pixel_scale(void) { return scale; }

static void preferred_transform(void *d, struct wl_surface *s, uint32_t transform) {}
static void preferred_scale(void *d, struct wl_surface *s, int32_t factor) {
    if (factor<1 || factor==scale) return;
    scale=factor;
    wl_surface_set_buffer_scale(s,scale);
    if (window) wl_egl_window_resize(window,width*scale,height*scale,0,0);
    dirty();
}
static const struct wl_surface_listener surface_events={
    .enter=output_event, .leave=leave_output, .preferred_buffer_scale=preferred_scale,
    .preferred_buffer_transform=preferred_transform
};
static void configure(void *d, struct xdg_surface *s, uint32_t serial) {
    xdg_surface_ack_configure(s,serial);
    configured=changed=1;
    if (window) wl_egl_window_resize(window,width*scale,height*scale,0,0);
    input(0,width,height);
}
static void resize(void *d, struct xdg_toplevel *top, int32_t w, int32_t h, struct wl_array *states) {
    if (top==panel_top) {
        uint32_t *state;
        panel_maximized=panel_active=0;
        wl_array_for_each(state, states) {
            if (*state==XDG_TOPLEVEL_STATE_ACTIVATED) panel_active=1;
            if (*state==XDG_TOPLEVEL_STATE_MAXIMIZED) panel_maximized=1;
        }
    }
    if (w>0 && h>0) { width=w; height=h; }
}
static void close_view(void *d, struct xdg_toplevel *top) { input(9,0,0); }
static const struct xdg_surface_listener configure_events={configure};
static const struct xdg_toplevel_listener top_events={.configure=resize,.close=close_view};

static void motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y) {
    if (profile && primary && !motion_time) motion_time=milliseconds();
    pos_x=wl_fixed_to_int(x); pos_y=wl_fixed_to_int(y);
    input(1,pos_x,pos_y);
}
static uint32_t entered_with;
static struct wl_pointer *pointing;
static struct wl_cursor_theme *shapes;
static void show_pointer(void) {
    if (!arrow || !pointing) return;
    struct wl_cursor_image *i=arrow->images[0];
    wl_pointer_set_cursor(pointing,entered_with,cursor_surface,i->hotspot_x,i->hotspot_y);
    wl_surface_attach(cursor_surface,wl_cursor_image_get_buffer(i),0,0);
    wl_surface_damage(cursor_surface,0,0,i->width,i->height);
    wl_surface_commit(cursor_surface);
}
// A name of the pointer theme. A theme without it keeps the present shape. "none" hides the pointer, for a shape that Native draws itself.
static int pointer_hidden;
void pointer_shape(const char *name) {
    if (!strcmp(name,"none")) {
        if (pointing && !pointer_hidden) wl_pointer_set_cursor(pointing,entered_with,NULL,0,0);
        pointer_hidden=1;
        return;
    }
    struct wl_cursor *next=shapes ? wl_cursor_theme_get_cursor(shapes,name):NULL;
    if (next && (next!=arrow || pointer_hidden)) { arrow=next; pointer_hidden=0; show_pointer(); }
}
// The styles lie beside the program, so they don't need Pacific Shell. The old theme stays loaded: its buffer can still be on the screen.
static struct wl_cursor_theme *pointer_load(const char *name) {
    struct wl_cursor_theme *theme=wl_cursor_theme_load(name,24,shm);
    if (theme && !wl_cursor_theme_get_cursor(theme,"nwse-resize")) {wl_cursor_theme_destroy(theme);theme=NULL;}
    return theme;
}
void pointer_style(const char *name) {
    static struct {char name[32];struct wl_cursor_theme *theme;} kept[4];
    char full[32];
    snprintf(full,sizeof full,"Nautica-%s",name);
    for (int i=0;i<4;i++) {
        if (!kept[i].theme) {
            if (!(kept[i].theme=pointer_load(full))) return;
            strcpy(kept[i].name,full);
        }
        if (strcmp(kept[i].name,full)) continue;
        struct wl_cursor *same=wl_cursor_theme_get_cursor(kept[i].theme,arrow ? arrow->name:"left_ptr");
        shapes=kept[i].theme;
        arrow=same ? same:wl_cursor_theme_get_cursor(shapes,"left_ptr");
        if (!pointer_hidden) show_pointer();
        return;
    }
}
static void entered(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y) {
    entered_with=serial; pointing=p;
    if (pointer_hidden) wl_pointer_set_cursor(pointing,serial,NULL,0,0);
    else show_pointer();
    motion(d,p,0,x,y);
}
static void out(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s) { input(1,-1,-1); }
static int swapped, reverse_axis;
static uint32_t press_time;
uint32_t pointer_press_time(void) { return press_time; }
static void button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t t, uint32_t code, uint32_t state) {
    if (code!=BTN_LEFT && code!=BTN_RIGHT) return;
    if (state==WL_POINTER_BUTTON_STATE_PRESSED && code==(unsigned)(swapped ? BTN_RIGHT:BTN_LEFT)) {
        primary=code; press_time=t;
        if (profile) event_time=milliseconds();
        panel_press=serial;
        input(2,pos_x,pos_y);
    } else if (state==WL_POINTER_BUTTON_STATE_RELEASED && code==(unsigned)primary) {primary=0;input(7,pos_x,pos_y);}
    else if (state==WL_POINTER_BUTTON_STATE_PRESSED) input(8,pos_x,pos_y);
}
static void axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t direction, wl_fixed_t value) {
    if (!direction) input(3,wl_fixed_to_int(value)*(reverse_axis ? -1:1),0);
}
static const struct wl_pointer_listener pointer_events={
    .enter=entered,.leave=out,.motion=motion,.button=button,.axis=axis
};
// Keep physical codes for release, even when the layout or modifiers change.
static uint32_t arrows[4];
unsigned arrow_chord(void) {
    unsigned mask=0;
    for (int i=0;i<4;i++) if (arrows[i]) mask|=1u<<i;
    return mask;
}
static void keymap(void *d, struct wl_keyboard *kb, uint32_t fmt, int fd, uint32_t size) {
    char *data=mmap(NULL,size,PROT_READ,MAP_PRIVATE,fd,0);
    close(fd);
    if (data==MAP_FAILED) return;
    struct xkb_keymap *map=xkb_keymap_new_from_string(context,data,XKB_KEYMAP_FORMAT_TEXT_V1,0);
    munmap(data,size);
    if (map) {
        memset(arrows,0,sizeof arrows);
        xkb_state_unref(keys);
        keys=xkb_state_new(map);
        xkb_keymap_unref(map);
    }
}
int shift_pressed(void) {
    return keys && xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_SHIFT,XKB_STATE_MODS_EFFECTIVE)>0;
}
int terminal_modifiers(void) {
    if (!keys) return 0;
    return shift_pressed()
        | ((xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_ALT,XKB_STATE_MODS_EFFECTIVE)>0)<<1)
        | ((xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_CTRL,XKB_STATE_MODS_EFFECTIVE)>0)<<2)
        | ((xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_LOGO,XKB_STATE_MODS_EFFECTIVE)>0)<<3);
}
static uint32_t held_key;
void stop_key_repeat(void) {held_key=0;}
static int repeat_rate, repeat_delay, override_rate, override_delay;
void input_settings(int rate,int delay,int left,int natural) {
    override_rate=rate;override_delay=delay;swapped=left;reverse_axis=natural;
    held_key=0;
}
static double next_repeat, notification_deadline, wake_deadline, pulse_deadline;
// A second moment to draw again, beside the one of the notifications.
void wake_at(double deadline) {wake_deadline=deadline;}
// A slower status refresh must not postpone an animation requested in the same frame.
void pulse_at(double deadline) {
    if (!pulse_deadline || deadline<pulse_deadline) pulse_deadline=deadline;
}
void notify_wakeup(double deadline) {notification_deadline=deadline;}
static void key_enter(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *a) { keyboard_here=s==surface; dirty(); }
static void key_leave(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s) {
    keyboard_here=0; dirty(); held_key=0; memset(arrows,0,sizeof arrows);
    if (accents) xkb_compose_state_reset(accents);
    input(27,1,0);
}
static void key(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t t, uint32_t code, uint32_t state) {
    if (state!=WL_KEYBOARD_KEY_STATE_PRESSED) {
        for (int i=0;i<4;i++) if (arrows[i]==code+8) arrows[i]=0;
        if (code+8==held_key) held_key=0;
        return;
    }
    held_key=0;
    if (!keys) return;
    int ctrl=xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_CTRL,XKB_STATE_MODS_EFFECTIVE);
    if (profile) event_time=milliseconds();
    int command_key=xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_LOGO,XKB_STATE_MODS_EFFECTIVE);
    xkb_keysym_t symbol=xkb_state_key_get_one_sym(keys,code+8);
    if (symbol>=XKB_KEY_Left && symbol<=XKB_KEY_Down) arrows[symbol-XKB_KEY_Left]=code+8;
    if (ctrl||command_key) {
        symbol=xkb_keysym_to_lower(symbol);
        if (accents) xkb_compose_state_reset(accents);
    }
    uint32_t scalar=xkb_state_key_get_utf32(keys,code+8);
    // Dead keys of layouts such as US International wait for the letter under them.
    if (accents && !ctrl && !command_key && xkb_compose_state_feed(accents,symbol)==XKB_COMPOSE_FEED_ACCEPTED) {
        enum xkb_compose_status status=xkb_compose_state_get_status(accents);
        if (status==XKB_COMPOSE_COMPOSING) return;
        if (status==XKB_COMPOSE_COMPOSED) {
            xkb_keysym_t made=xkb_compose_state_get_one_sym(accents);
            scalar=xkb_keysym_to_utf32(made);
            xkb_compose_state_reset(accents);
            if (scalar) input(4,0,scalar);
            return;
        }
        if (status==XKB_COMPOSE_CANCELLED) { xkb_compose_state_reset(accents); return; }
    }
    if (!ctrl && !command_key && (override_rate || repeat_rate>0) &&
        (scalar>=32 || symbol==XKB_KEY_BackSpace || symbol==XKB_KEY_Delete ||
         (symbol>=XKB_KEY_Left && symbol<=XKB_KEY_Page_Down)) &&
        xkb_keymap_key_repeats(xkb_state_get_keymap(keys),code+8)) {
        held_key=code+8;
        next_repeat=milliseconds()+(override_delay ? override_delay:repeat_delay);
    }
    input((ctrl||command_key)?5:4,symbol,scalar);
}
static void mods(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t down, uint32_t latched, uint32_t locked, uint32_t group) {
    if (!keys) return;
    int before=xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_LOGO,XKB_STATE_MODS_EFFECTIVE)>0;
    xkb_state_update_mask(keys,down,latched,locked,0,0,group);
    if (before && xkb_state_mod_name_is_active(keys,XKB_MOD_NAME_LOGO,XKB_STATE_MODS_EFFECTIVE)<=0) input(27,0,0);
}
static void repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {
    held_key=0;
    repeat_rate=rate>120 ? 120:rate;
    repeat_delay=delay>0 ? delay:1;
}
static const struct wl_keyboard_listener keyboard_events={keymap,key_enter,key_leave,key,mods,repeat};
static void capabilities(void *d, struct wl_seat *s, uint32_t flags) {
    static struct wl_pointer *pointer;
    static struct wl_keyboard *keyboard;
    if (flags & WL_SEAT_CAPABILITY_POINTER) {
        if (!pointer) wl_pointer_add_listener(pointer=wl_seat_get_pointer(s),&pointer_events,NULL);
    } else if (pointer) { wl_pointer_release(pointer); pointer=NULL; }
    if (flags & WL_SEAT_CAPABILITY_KEYBOARD) {
        if (!keyboard) wl_keyboard_add_listener(keyboard=wl_seat_get_keyboard(s),&keyboard_events,NULL);
    } else if (keyboard) { held_key=0; memset(arrows,0,sizeof arrows); wl_keyboard_release(keyboard); keyboard=NULL; }
}
static void seat_name(void *d,struct wl_seat *s,const char *name) {}
static const struct wl_seat_listener seat_events={capabilities,seat_name};

static int no_exec(void) {
    scmp_filter_ctx f=seccomp_init(SCMP_ACT_ALLOW);
    if (!f) return 0;
    int ok=!seccomp_attr_set(f,SCMP_FLTATR_CTL_TSYNC,1)
        && !seccomp_rule_add(f,SCMP_ACT_ERRNO(EPERM),SCMP_SYS(execve),0)
        && !seccomp_rule_add(f,SCMP_ACT_ERRNO(EPERM),SCMP_SYS(execveat),0)
        && !seccomp_load(f);
    seccomp_release(f);
    return ok;
}
int connect_desktop(void) {
    // glibc raises its limit for buffers of their own to the largest one ever freed, and from then on a picture stays in the
    // arena of whichever worker thread held it: 4 MB more with nearly every screenshot. Fixed limits give such buffers back.
    mallopt(M_MMAP_THRESHOLD,1<<20);
    mallopt(M_TRIM_THRESHOLD,4<<20);
    struct rlimit no_core={0,0};
    if (setrlimit(RLIMIT_CORE,&no_core)!=0 || prctl(PR_SET_DUMPABLE,0L,0L,0L,0L)!=0) return 0;
    profile=getenv("PACIFIC_PROFILE") != NULL;
    monitoring=access("/run/health/request",F_OK)==0;
    generation=(unsigned long)(milliseconds()*1000);
    if (!no_exec()) return 0;
    ready_fd=eventfd(0,EFD_CLOEXEC|EFD_NONBLOCK);
    if (ready_fd<0) return 0;

    const char *font="/usr/share/fonts/inter/Inter.ttc";
    if (FT_Init_FreeType(&ft) || FT_New_Face(ft,font,0,&regular) ||
        FT_New_Face(ft,font,3,&italic) || FT_New_Face(ft,font,15,&boldItalic) ||
        FT_New_Face(ft,font,10,&medium) || FT_New_Face(ft,font,14,&bold) ||
        FT_New_Face(ft,font,12,&semibold) || FT_New_Face(ft,font,30,&heading)) return 0;
    // Characters that Inter lacks, and emoji. Native also starts without these fonts.
    const char *more[]={"/usr/share/fonts/TTF/DejaVuSans.ttf","/usr/share/fonts/noto/NotoSansSymbols2-Regular.ttf",
                        "/usr/share/fonts/noto/NotoSansMath-Regular.ttf","/usr/share/fonts/noto/NotoSansSymbols-Regular.ttf"};
    for (int i=0;i<4;i++) if (FT_New_Face(ft,more[i],0,&others[i])) others[i]=NULL;
    const char *color="/usr/share/fonts/noto/NotoColorEmoji.ttf";
    if (FT_New_Face(ft,color,0,&emoji) || !emoji->num_fixed_sizes || FT_Select_Size(emoji,0)) emoji=NULL;
    if (emoji) {
        hb_blob_t *blob=hb_blob_create_from_file(color);
        hb_face_t *shapes=hb_face_create(blob,0);
        emoji_shapes=hb_font_create(shapes);
        hb_face_destroy(shapes);hb_blob_destroy(blob);
    }
    if (FT_New_Face(ft,"/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",0,&mono)) mono=regular;
    if (FT_New_Face(ft,"/usr/share/fonts/TTF/JetBrainsMono-Bold.ttf",0,&mono_bold)) mono_bold=mono;
    context=xkb_context_new(XKB_CONTEXT_NO_ENVIRONMENT_NAMES);
    struct xkb_compose_table *table=context ? xkb_compose_table_new_from_locale(context,"en_US.UTF-8",XKB_COMPOSE_COMPILE_NO_FLAGS):NULL;
    if (table) { accents=xkb_compose_state_new(table,XKB_COMPOSE_STATE_NO_FLAGS); xkb_compose_table_unref(table); }
    panel_parent=getenv("PACIFIC_PANEL_PARENT");
    display=wl_display_connect(NULL);
    if (!context || !display) return 0;
    wl_registry_add_listener(wl_display_get_registry(display),&globals,NULL);
    if (wl_display_roundtrip(display)<0 || !seat || !wm || !compositor || !shm) return 0;
    xdg_wm_base_add_listener(wm,&wm_events,NULL);
    setenv("XCURSOR_PATH","pointers:/usr/share/icons",1);
    // Pacific's own pointers, measured from Apple's. Without them, the theme of the system.
    struct wl_cursor_theme *theme=pointer_load("Nautica-Classic");
    if (!theme) theme=pointer_load("Pacific");
    if (!theme) theme=wl_cursor_theme_load(NULL,24,shm);
    shapes=theme;
    if (theme) arrow=wl_cursor_theme_get_cursor(theme,"left_ptr");
    cursor_surface=wl_compositor_create_surface(compositor);
    wl_seat_add_listener(seat,&seat_events,NULL);
    surface=wl_compositor_create_surface(compositor);
    wl_surface_add_listener(surface,&surface_events,NULL);
    struct xdg_surface *xdg=xdg_wm_base_get_xdg_surface(wm,surface);
    xdg_surface_add_listener(xdg,&configure_events,NULL);
    struct xdg_toplevel *top=xdg_surface_get_toplevel(xdg);
    xdg_toplevel_add_listener(top,&top_events,NULL);
    if (getenv("PACIFIC_NOTE_WINDOWS")) {
        panel_top=top;
        xdg_toplevel_set_app_id(top,"local.pacific.Native.Stickies");
        xdg_toplevel_set_title(top,"Stickies");
        xdg_toplevel_set_maximized(top);
    } else if (getenv("PACIFIC_ACTIVITY_WINDOW")) {
        panel_top=top; width=968; height=552;
        xdg_toplevel_set_app_id(top,"local.pacific.Native.ActivityMonitor");
        xdg_toplevel_set_title(top,"Activity Monitor");
        xdg_toplevel_set_min_size(top,816,400);
    } else if (panel_parent) {
        panel_top=top; width=760; height=508;
        xdg_toplevel_set_app_id(top,"local.pacific.Native.FilePanel");
        xdg_toplevel_set_title(top,"Finder");
        xdg_toplevel_set_min_size(top,530,340);
        if (*panel_parent && importer2)
            zxdg_imported_v2_set_parent_of(zxdg_importer_v2_import_toplevel(importer2,panel_parent),surface);
        else if (*panel_parent && importer1)
            zxdg_imported_v1_set_parent_of(zxdg_importer_v1_import(importer1,panel_parent),surface);
        if (dialogs && getenv("PACIFIC_PANEL_MODAL") && *getenv("PACIFIC_PANEL_MODAL")=='1')
            xdg_dialog_v1_set_modal(xdg_wm_dialog_v1_get_xdg_dialog(dialogs,top));
    } else {
        xdg_toplevel_set_app_id(top,"local.pacific.Native");
        xdg_toplevel_set_title(top,"Pacific-Native");
        xdg_toplevel_set_maximized(top);
    }
    wl_surface_commit(surface);
    while (!configured) if (wl_display_dispatch(display)<0) return 0;
    egl=eglGetDisplay((EGLNativeDisplayType)display);
    if (!eglInitialize(egl,NULL,NULL) || !eglBindAPI(EGL_OPENGL_ES_API)) return 0;
    window=wl_egl_window_create(surface,width*scale,height*scale);
    if (!window) return 0;
    // Budget 128 MiB for the multisampled colour buffer at startup. Keep the software rescue path cheap.
    size_t pixels=(size_t)width*height*scale*scale;
    const int levels[]={8,4,2,0};
    for (size_t i=0;i<sizeof levels/sizeof levels[0];i++) {
        int samples=levels[i];
        if (samples && (getenv("LIBGL_ALWAYS_SOFTWARE") || pixels*samples*4>128*1024*1024)) continue;
        EGLint choose[]={EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES3_BIT,
                         EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,getenv("PACIFIC_NOTE_WINDOWS") ? 8 : 0,
                         EGL_SAMPLE_BUFFERS,samples>0,EGL_SAMPLES,samples,EGL_NONE};
        EGLConfig config;
        EGLint count,actual;
        if (!eglChooseConfig(egl,choose,&config,1,&count) || !count ||
            !eglGetConfigAttrib(egl,config,EGL_SAMPLES,&actual) || actual>samples) continue;
        EGLint attrs[]={EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE};
        EGLContext gpu=eglCreateContext(egl,config,EGL_NO_CONTEXT,attrs);
        if (gpu==EGL_NO_CONTEXT) continue;
        framebuffer=eglCreateWindowSurface(egl,config,(EGLNativeWindowType)window,NULL);
        if (framebuffer!=EGL_NO_SURFACE && eglMakeCurrent(egl,framebuffer,framebuffer,gpu)) {
            eglSwapInterval(egl,0);
            GLint active=0;
            glGetIntegerv(GL_SAMPLES,&active);
            fprintf(stderr,"Swift shell · %s · %s · MSAA samples %d\n",glGetString(GL_RENDERER),glGetString(GL_VERSION),active);
            return 1;
        }
        if (framebuffer!=EGL_NO_SURFACE) eglDestroySurface(egl,framebuffer);
        eglDestroyContext(egl,gpu);
    }
    return 0;
}
static void done(void *d, struct wl_callback *callback, uint32_t when) {
    if (d) fprintf(stderr,"probe ready %lu %.6f\n",(unsigned long)d,milliseconds());
    wl_callback_destroy(callback);
    --pending_frames;
}
static const struct wl_callback_listener frame_events={done};
static struct wl_region *targets;
int scene_begin(void) {
    targets=wl_compositor_create_region(compositor);
    glClearColor(0,0,0,0);
    glClear(GL_COLOR_BUFFER_BIT);
    glBlendFuncSeparate(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA,GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
    return panel_active;
}
void scene_target(int x,int y,int w,int h) {
    if (targets && w>0 && h>0) wl_region_add(targets,x,y,w,h);
}
// One synchronized, input-transparent surface per drag. Position-only commits
// leave the parent's EGL buffer intact. Dimensions are in surface coordinates.
static struct wl_surface *preview;
static struct wl_subsurface *preview_role;
static struct wl_buffer *preview_buffer;
static int preview_moved,preview_hiding;

// Color the preview once per drag. The compositor receives premultiplied pixels.
static uint32_t preview_fill(int rgb,int alpha,int white) {
    uint32_t result=(uint32_t)alpha<<24;
    for (int shift=0;shift<=16;shift+=8) {
        int c=(rgb>>shift)&255;
        c=(c*(100-white)+255*white)/100;
        result|=(uint32_t)(c*alpha/255)<<shift;
    }
    return result;
}
int preview_start(int x,int y,int w,int h,int solid,int accent) {
    if (!subcompositor || preview || w<32 || h<32 || w>8192 || h>8192 || w*h>16*1024*1024) return 0;
    int bytes=w*h*4;
    int fd=memfd_create("window-preview",MFD_CLOEXEC);
    if (fd<0) return 0;
    if (ftruncate(fd,bytes)) { close(fd); return 0; }
    uint32_t *pixels=mmap(NULL,bytes,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    if (pixels==MAP_FAILED) { close(fd); return 0; }
    // Premultiplied ARGB. A dark outer keyline and light inner edge stay
    // visible over both light documents and dark wallpaper.
    static const int inset[]={7,5,4,3,2,1,1,0};
    uint32_t header=solid ? 0xff739bba:0x98477090,body=solid ? 0xffb4cce0:0x50223b4d;
    uint32_t rim=0xff315880,inner=0xffbddfff;
    if (accent>=0) {
        header=preview_fill(accent,solid ? 255:152,35);
        body=preview_fill(accent,solid ? 255:80,62);
        rim=0xff000000u|((accent&0xfefefe)>>1);
        inner=preview_fill(accent,255,77);
    }
    for (int j=0;j<h;j++) {
        int edge=MIN(j,h-1-j),left=edge<8 ? inset[edge]:0;
        uint32_t fill=j<30 ? header:body;
        uint32_t *row=pixels+j*w;
        for (int i=left;i<w-left;i++) row[i]=fill;
        if (!edge) {
            for (int i=left;i<w-left;i++) row[i]=rim;
        } else {
            row[left]=row[w-1-left]=rim;
            if (edge==1) {
                for (int i=left+1;i<w-left-1;i++) row[i]=inner;
            } else row[left+1]=row[w-2-left]=inner;
        }
    }
    munmap(pixels,bytes);
    struct wl_shm_pool *pool=wl_shm_create_pool(shm,fd,bytes);
    close(fd);
    if (!pool) return 0;
    preview_buffer=wl_shm_pool_create_buffer(pool,0,w,h,w*4,WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    if (!preview_buffer) return 0;
    preview=wl_compositor_create_surface(compositor);
    struct wl_region *empty=wl_compositor_create_region(compositor);
    if (preview && empty) preview_role=wl_subcompositor_get_subsurface(subcompositor,preview,surface);
    if (!preview_role) {
        if (empty) wl_region_destroy(empty);
        if (preview) wl_surface_destroy(preview);
        preview=NULL;
        wl_buffer_destroy(preview_buffer);
        preview_buffer=NULL;
        return 0;
    }
    wl_surface_set_input_region(preview,empty);
    wl_region_destroy(empty);
    wl_subsurface_set_position(preview_role,x,y);
    wl_surface_attach(preview,preview_buffer,0,0);
    wl_surface_damage(preview,0,0,w,h);
    wl_surface_commit(preview);
    return 1;
}

void preview_position(int x,int y) {
    if (!preview_role || preview_hiding) return;
    wl_subsurface_set_position(preview_role,x,y);
    preview_moved=1;
}

void preview_end(void) {
    if (!preview || preview_hiding) return;
    // Unmap on the same parent commit that restores the detailed window.
    wl_surface_attach(preview,NULL,0,0);
    wl_surface_commit(preview);
    preview_hiding=1;
    preview_moved=0;
    dirty();
}

static void submit_frame(int move_only) {
    if (targets) {
        wl_surface_set_input_region(surface,targets);
        wl_region_destroy(targets);
        targets=NULL;
    }
    double queued=motion_time ? milliseconds():0;
    void *tag=motion_time ? (void*)++frame_id:NULL;
    if (tag && feedback) {
        struct wp_presentation_feedback *f=wp_presentation_feedback(feedback,surface);
        wp_presentation_feedback_add_listener(f,&timestamps,tag);
    }
    wl_callback_add_listener(wl_surface_frame(surface),&frame_events,tag);
    ++pending_frames;
    preview_moved=0;
    if (move_only) wl_surface_commit(surface);
    else if (!eglSwapBuffers(egl,framebuffer)) { leave(); return; }
    if (preview_hiding) {
        wl_subsurface_destroy(preview_role);
        wl_surface_destroy(preview);
        wl_buffer_destroy(preview_buffer);
        preview_role=NULL; preview=NULL; preview_buffer=NULL; preview_hiding=0;
    }
    if (profile) {
        if (move_only) fprintf(stderr,"probe preview %lu\n",(unsigned long)tag);
        static int first=1;
        if (first) fprintf(stderr,"first frame %.3f\n",milliseconds());
        else if (event_time) fprintf(stderr,"input to submit %.3f\n",milliseconds()-event_time);
        if (motion_time) {
            double submitted=milliseconds();
            fprintf(stderr,"probe drag %lu %.6f %.6f %.6f %.6f %.6f\n",(unsigned long)tag,motion_time,build_start,flush_start,queued,submitted);
            fprintf(stderr,"drag submit %.3f %.3f\n",submitted,submitted-motion_time);
            motion_time=0;
        }
        first=0; event_time=0;
    }
}
void present(void) { submit_frame(0); }
void preview_present(void) { probe_flush(); submit_frame(1); }

// A selection can supersede a hover before its callback. Never queue a third frame.
static bool frame_due(void) {
    return (changed || preview_moved) && (pending_frames==0 || (priority_frame && pending_frames==1));
}

int wait_for_events(void) {
    static int notes=-1,preferences=-1,bluetooth=-1,traffic=-1,throughput=-1,recorder=-1,forecast=-2, firewall=-1, network=-1, hardware=-1, mail=-1, shield=-1, bootusb=-1, storage=-1, usage=-1, system_info=-1, patches=-1, documents=-1, github=-1, insights=-1, assistant=-1, applications=-1, activity=-1, player=-1, music=-1, camera=-1, preview=-1, knowledge=-1, windows=-1, extensions=-1, front=-1, clipboard=-1, variants=-1, pilot=-1;
    if (forecast==-2) {
        forecast=inotify_init1(IN_CLOEXEC|IN_NONBLOCK);
        if (forecast>=0) {
            inotify_add_watch(forecast,"/run/forecast",IN_MOVED_TO|IN_DELETE);
            if (getenv("PACIFIC_SEPARATE_STICKIES")) {
                notes=inotify_add_watch(forecast,"/run/notes",IN_MOVED_TO);
                input(50,0,0);
            }
            preferences=inotify_add_watch(forecast,"/run/native-data/Preferences",IN_MOVED_TO|IN_CLOSE_WRITE|IN_DELETE);
            patches=inotify_add_watch(forecast,"/run/patch-review",IN_MOVED_TO|IN_DELETE);
            applications=inotify_add_watch(forecast,"/run/applications",IN_MOVED_TO);
            recorder=inotify_add_watch(forecast,"/run/recorder",IN_MOVED_TO);
            // setupAudio can receive its first atomic reply before this watch exists.
            if (recorder>=0 && access("/run/recorder/status",F_OK)==0) input(36,0,0);
            if (recorder>=0 && access("/run/recorder/listeners",F_OK)==0) input(37,0,0);
            player=inotify_add_watch(forecast,"/run/player",IN_MOVED_TO);
            music=inotify_add_watch(forecast,"/run/music",IN_MOVED_TO);
            camera=inotify_add_watch(forecast,"/run/camera",IN_MOVED_TO);
            preview=inotify_add_watch(forecast,"/run/preview",IN_MOVED_TO);
            extensions=inotify_add_watch(forecast,"/run/extensions",IN_MOVED_TO);
            activity=inotify_add_watch(forecast,"/run/activity",IN_MOVED_TO);
            documents=inotify_add_watch(forecast,"/run/documents",IN_MOVED_TO);
            github=inotify_add_watch(forecast,"/run/github",IN_MOVED_TO);
            insights=inotify_add_watch(forecast,"/run/insights",IN_MOVED_TO);
            assistant=inotify_add_watch(forecast,"/run/assistant",IN_MOVED_TO);
            knowledge=inotify_add_watch(forecast,"/run/knowledge",IN_MOVED_TO);
            windows=inotify_add_watch(forecast,"/run/windows",IN_MOVED_TO);
            front=inotify_add_watch(forecast,"/run/front",IN_MOVED_TO);
            clipboard=inotify_add_watch(forecast,"/run/clipboard",IN_MOVED_TO);
            if (clipboard>=0) input(28,0,0);
            variants=inotify_add_watch(forecast,"/run/variants",IN_MOVED_TO);
            bluetooth=inotify_add_watch(forecast,"/run/bluetooth",IN_MOVED_TO);
            traffic=inotify_add_watch(forecast,"/run/traffic",IN_MOVED_TO);
            throughput=inotify_add_watch(forecast,"/run/throughput",IN_MOVED_TO);
            pilot=inotify_add_watch(forecast,"/run/pilot",IN_MOVED_TO);
            shield=inotify_add_watch(forecast,"/run/shield",IN_MOVED_TO);
            mail=inotify_add_watch(forecast,"/run/mail",IN_MOVED_TO);
            hardware=inotify_add_watch(forecast,"/run/hardware",IN_MOVED_TO);
            bootusb=inotify_add_watch(forecast,"/run/bootusb",IN_MOVED_TO);
            storage=inotify_add_watch(forecast,"/run/storage",IN_MOVED_TO);
            usage=inotify_add_watch(forecast,"/run/usage",IN_MOVED_TO);
            system_info=inotify_add_watch(forecast,"/run/system",IN_MOVED_TO);
            network=inotify_add_watch(forecast,"/run/network",IN_MOVED_TO);
            firewall=inotify_add_watch(forecast,"/run/firewall",IN_MOVED_TO);
        }
    }
    while (!closing) {
        int minute=time(NULL)/(seconds?1:60);
        if (minute!=last_minute) { dirty(); last_minute=minute; }
        if (monitoring) heartbeat(milliseconds());
        if (frame_due()) {
            int event=changed ? 1:2;
            if (profile && priority_frame) fprintf(stderr,"probe priority %d\n",pending_frames);
            priority_frame=false;
            changed=0;
            if (profile) build_start=milliseconds();
            return event;
        }
        while (wl_display_prepare_read(display)) {
            if (wl_display_dispatch_pending(display)<0) return 0;
        }
        if (closing || frame_due()) { wl_display_cancel_read(display); continue; }
        int write_pending=wl_display_flush(display)<0 && errno==EAGAIN;
        struct pollfd fds[5+TERMINAL_FDS]={{wl_display_get_fd(display),POLLIN|(write_pending?POLLOUT:0),0},{0,POLLIN,0},{ready_fd,POLLIN,0},{forecast,POLLIN,0}};
        int timeout=seconds?1000:1000*(60-time(NULL)%60);
        if (monitoring) {
            int delay=(int)(next_beat-milliseconds()+.999);
            if (delay<timeout) timeout=delay>0 ? delay:0;
        }
        if (held_key) {
            int delay=(int)(next_repeat-milliseconds()+0.999);
            if (delay<timeout) timeout=delay>0 ? delay:0;
        }
        if (notification_deadline>0) {
            int delay=(int)((notification_deadline-frame_time())*1000.0+0.999);
            if (delay<timeout) timeout=delay>0 ? delay:0;
        }
        if (wake_deadline>0) {
            int delay=(int)((wake_deadline-frame_time())*1000.0+0.999);
            if (delay<timeout) timeout=delay>0 ? delay:0;
        }
        if (pulse_deadline>0) {
            int delay=(int)((pulse_deadline-frame_time())*1000.0+0.999);
            if (delay<timeout) timeout=delay>0 ? delay:0;
        }
        timeout=terminal_watch(fds+4,timeout);
        struct pollfd *requests=fds+4+TERMINAL_FDS;
        *requests=(struct pollfd){.fd=action_fd,.events=POLLIN};
        int result=poll(fds,5+TERMINAL_FDS,timeout);
        if (requests->revents & (POLLHUP|POLLERR|POLLNVAL)) {
            close(action_fd);action_fd=-1;controls=-1;
        } else if (requests->revents & POLLIN) dirty();
        if (pulse_deadline>0 && frame_time()>=pulse_deadline) { pulse_deadline=0; dirty(); }
        if (notification_deadline>0 && frame_time()>=notification_deadline) {
            notification_deadline=0;
            dirty();
        }
        if (wake_deadline>0 && frame_time()>=wake_deadline) { wake_deadline=0; dirty(); }
        if (fds[0].revents & POLLIN) {
            if (wl_display_read_events(display)<0 || wl_display_dispatch_pending(display)<0) return 0;
        } else wl_display_cancel_read(display);
        if ((result<0 && errno!=EINTR) || (fds[0].revents&(POLLERR|POLLHUP))) return 0;
        if (result>0) terminal_dispatch(fds+4);
        if (held_key && keys && milliseconds()>=next_repeat) {
            next_repeat=milliseconds()+1000.0/(override_rate ? override_rate:repeat_rate);
            input(4,xkb_state_key_get_one_sym(keys,held_key),xkb_state_key_get_utf32(keys,held_key));
        }
        if (fds[3].revents & POLLIN) {
            _Alignas(struct inotify_event) char changes[4096];
            ssize_t length=read(forecast,changes,sizeof changes);
            for (ssize_t pos=0;pos<length;) {
                const struct inotify_event *event=(const struct inotify_event *)(changes+pos);
                if (event->wd==notes && event->len && !strcmp(event->name,"status")) input(50,0,0);
                else if (event->wd==preferences && event->len && !strncmp(event->name,"org.pacific.",12)) {
                    extern void preference_event(const char *);
                    preference_event(event->name);
                } else if (event->wd==firewall && event->len && !strcmp(event->name,"status"))
                    input(11,0,0);
                else if (event->wd==network && event->len && !strcmp(event->name,"status")) input(12,0,0);
                else if (event->wd==patches && event->len && (!strcmp(event->name,"Review.plist") || !strcmp(event->name,"Patches.plist"))) input(15,0,0);
                else if (event->wd==applications && event->len && !strcmp(event->name,"status")) input(17,0,0);
                else if (event->wd==recorder && event->len && !strcmp(event->name,"status")) input(36,0,0);
                else if (event->wd==recorder && event->len && !strcmp(event->name,"listeners")) input(37,0,0);
                else if (event->wd==music && event->len && !strcmp(event->name,"status")) input(52,0,0);
                else if (event->wd==player && event->len && !strcmp(event->name,"status")) input(19,0,0);
                else if (event->wd==camera) {
                    if (event->len && (!strcmp(event->name,"status") || !strcmp(event->name,"folders"))) input(21,0,0);
                }
                else if (event->wd==preview) {
                    if (event->len && (!strcmp(event->name,"status") || !strcmp(event->name,"folders"))) input(22,0,0);
                }
                else if (event->wd==front && event->len && !strcmp(event->name,"status")) input(26,0,0);
                else if (event->wd==front && event->len && !strcmp(event->name,"windows")) input(29,0,0);
                else if (event->wd==front && event->len && !strcmp(event->name,"screen")) input(32,0,0);
                else if (event->wd==clipboard && event->len) {
                    if (!strcmp(event->name,"status")) input(28,0,0);
                    else if (!strcmp(event->name,"provide")) input(33,0,0);
                    else if (!strcmp(event->name,"answer")) input(34,0,0);
                    else if (!strcmp(event->name,"history")) input(35,0,0);
                }
                else if (event->wd==variants) {
                    if (event->len && !strcmp(event->name,"status")) input(30,0,0);
                }
                else if (event->wd==bluetooth && event->len && !strcmp(event->name,"status")) input(42,0,0);
                else if (event->wd==traffic && event->len && !strcmp(event->name,"status")) input(41,0,0);
                else if (event->wd==throughput && event->len && !strcmp(event->name,"status")) input(51,0,0);
                else if (event->wd==pilot && event->len && !strcmp(event->name,"status")) input(31,0,0);
                else if (event->wd==extensions && event->len && !strcmp(event->name,"status")) input(25,0,0);
                else if (event->wd==activity && event->len && !strcmp(event->name,"status")) input(18,0,0);
                else if (event->wd==documents && event->len && !strcmp(event->name,"status")) input(40,0,0);
                else if (event->wd==github && event->len && !strcmp(event->name,"status")) input(39,0,0);
                else if (event->wd==insights && event->len && !strcmp(event->name,"status")) input(38,0,0);
                else if (event->wd==assistant && event->len && !strcmp(event->name,"status")) input(16,0,0);
                else if (event->wd==knowledge && event->len && !strcmp(event->name,"status")) input(23,0,0);
                else if (event->wd==windows && event->len && !strcmp(event->name,"status")) input(24,0,0);
                else if (event->wd==shield && event->len && !strcmp(event->name,"status")) input(45,0,0);
                else if (event->wd==mail && event->len && !strcmp(event->name,"status")) input(44,0,0);
                else if (event->wd==hardware && event->len && !strcmp(event->name,"status")) input(14,0,0);
                else if (event->wd==hardware && event->len && !strcmp(event->name,"sound")) input(46,0,0);
                else if (event->wd==bootusb && event->len && !strcmp(event->name,"status")) input(48,0,0);
                else if (event->wd==storage && event->len && !strcmp(event->name,"status")) input(47,0,0);
                else if (event->wd==usage && event->len && !strcmp(event->name,"status")) input(49,0,0);
                else if (event->wd==system_info && event->len && !strcmp(event->name,"Arch.plist")) input(43,0,0);
                else if (event->wd==system_info && event->len && !strcmp(event->name,"status")) input(13,0,0);
                else input(10,0,0);
                pos+=sizeof *event+event->len;
            }
        }
        if (fds[2].revents & POLLIN) {
            eventfd_t completed;
            if (eventfd_read(ready_fd,&completed)==0) dirty();
        }
        if (fds[1].revents) {
            char data[128];
            if (read(0,data,getenv("PACIFIC_NOTE_WINDOWS") ? 1:sizeof data)<=0) return 0;
            input(6,data[0],0);
        }
    }
    return 0;
}
unsigned char *load_png(const char *name, int *w, int *h) {
    png_image image={.version=PNG_IMAGE_VERSION};
    if (!png_image_begin_read_from_file(&image,name)) return NULL;
    if (image.width>8192 || image.height>8192) { png_image_free(&image); return NULL; }
    image.format=PNG_FORMAT_RGBA;
    unsigned char *data=malloc(PNG_IMAGE_SIZE(image));
    *w=image.width; *h=image.height;
    if (!data || !png_image_finish_read(&image,NULL,data,0,NULL)) { free(data); data=NULL; }
    png_image_free(&image);
    return data;
}
static FT_Face *ui;
int interface_font(int family) {
    static FT_Face sets[2][5];
    static const char *names[]={"NotoSans","NotoSerif"};
    static const char *styles[]={"Regular","Italic","Medium","Bold","BoldItalic"};
    ui=NULL;
    if (family<1 || family>2) return family==0;
    FT_Face *set=sets[family-1];
    if (!set[0]) {
        for (int i=0;i<5;i++) {
            char path[128];
            snprintf(path,sizeof path,"/usr/share/fonts/noto/%s-%s.ttf",names[family-1],styles[i]);
            if (FT_New_Face(ft,path,0,&set[i])) {
                while (i>0) {FT_Done_Face(set[--i]);set[i]=NULL;}
                return 0;
            }
        }
    }
    ui=set;
    return 1;
}
static FT_Face typeface(int index) {
    switch (index) {
        case 20:return mono;
        case 21:return mono_bold;
        case 3:return ui ? ui[1]:italic;
        case 15:return ui ? ui[4]:boldItalic;
        case 10:case 11:return ui ? ui[2]:medium;
        case 12:return ui ? ui[3]:semibold;
        case 14:return ui ? ui[3]:bold;
        case 30:return ui ? ui[3]:heading;
        default:return ui ? ui[0]:regular;
    }
}
// Match Terminal.swift's cell and Renderer.swift's baseline. The atlas copies
// this scratch bitmap on a cache miss, just as it copies FreeType's bitmap.
static Glyph braille(uint32_t dots, int size, bool heavy) {
    static unsigned char pixels[160*256];
    static const unsigned char bits[4][2]={{1,8},{2,16},{4,32},{64,128}};
    int advance=MAX(5,(size*6+5)/10), pitch=size+3;
    if (!dots) return (Glyph){.advance=advance};
    int w=advance*scale, h=pitch*scale;
    float dx=w/2.f, dy=h/4.f;
    float radius=fminf(dx,dy)*(heavy ? .38f:.32f);
    for (int y=0;y<h;y++) {
        int row=4*y/h;
        float ty=y+.5f-(row+.5f)*dy;
        for (int x=0;x<w;x++) {
            int col=2*x/w;
            float tx=x+.5f-(col+.5f)*dx;
            float coverage=radius+.5f-sqrtf(tx*tx+ty*ty);
            pixels[y*w+x]=(dots & bits[row][col]) ? (unsigned char)(255*CLAMP(coverage,0,1)+.5f):0;
        }
    }
    return (Glyph){w,h,0,(pitch/2+size*3/8)*scale,advance,pixels};
}
Glyph glyph(uint32_t scalar, int height, int face_index) {
    FT_Face face=typeface(face_index);
    if (!FT_Get_Char_Index(face,scalar)) {
        // Only substitute missing monospaced patterns. Bound the scratch
        // bitmap before multiplying by the compositor's scale factor.
        if ((face_index==20 || face_index==21) && scalar>=0x2800 && scalar<=0x28ff &&
            height>=9 && height<=28 && scale<=8)
            return braille(scalar-0x2800,height,face_index==21);
        if (FT_Get_Char_Index(regular,scalar)) face=regular;
        else for (int i=0;i<4;i++) if (others[i] && FT_Get_Char_Index(others[i],scalar)) { face=others[i]; break; }
    }
    // Small buttons are half a pixel smaller than the size that is asked for.
    if (face_index==11) FT_Set_Char_Size(face,0,height*64-32,72,72);
    else FT_Set_Pixel_Sizes(face,0,height);
    if (FT_Load_Char(face,scalar,FT_LOAD_TARGET_LIGHT)) return (Glyph){0};
    // Retain logical advances so labels and insertion points do not reflow
    // when the compositor changes scale. Only uncached glyphs take this path.
    int advance=(face->glyph->advance.x+32)>>6;
    if (scale!=1) {
        if (face_index==11) FT_Set_Char_Size(face,0,(height*64-32)*scale,72,72);
        else FT_Set_Pixel_Sizes(face,0,height*scale);
        if (FT_Load_Char(face,scalar,FT_LOAD_TARGET_LIGHT)) return (Glyph){0};
    }
    FT_GlyphSlot g=face->glyph;
    if (FT_Render_Glyph(g,FT_RENDER_MODE_NORMAL)) return (Glyph){0};
    return (Glyph){g->bitmap.width,g->bitmap.rows,g->bitmap_left,g->bitmap_top,
                   advance,g->bitmap.buffer};
}
// The one glyph of a whole emoji, such as a family or a flag. 0 if the font has none.
int emoji_index(const uint32_t *chars, int count) {
    if (!emoji) return 0;
    hb_buffer_t *text=hb_buffer_create();
    hb_buffer_add_utf32(text,chars,count,0,count);
    hb_buffer_guess_segment_properties(text);
    hb_buffer_set_flags(text,HB_BUFFER_FLAG_REMOVE_DEFAULT_IGNORABLES);
    hb_shape(emoji_shapes,text,NULL,0);
    unsigned int n=0;
    hb_glyph_info_t *found=hb_buffer_get_glyph_infos(text,&n);
    int index=n==1 ? (int)found[0].codepoint:0;
    hb_buffer_destroy(text);
    return index;
}
// RGBA pixels that the caller frees. The font has one large picture for each, which is averaged down.
Glyph emoji_glyph(int index, int height) {
    if (!emoji || FT_Load_Glyph(emoji,index,FT_LOAD_COLOR)) return (Glyph){0};
    FT_GlyphSlot g=emoji->glyph;
    if (g->bitmap.pixel_mode!=FT_PIXEL_MODE_BGRA || !g->bitmap.width || !g->bitmap.rows) return (Glyph){0};
    double shrink=(double)height*scale/emoji->available_sizes[0].x_ppem*64;
    int w=(int)lround(g->bitmap.width*shrink), h=(int)lround(g->bitmap.rows*shrink);
    if (w<1) w=1;
    if (h<1) h=1;
    unsigned char *out=malloc((size_t)w*h*4);
    if (!out) return (Glyph){0};
    double sx=(double)g->bitmap.width/w, sy=(double)g->bitmap.rows/h;
    for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
        double sum[4]={0}, area=0, x0=x*sx, x1=x0+sx, y0=y*sy, y1=y0+sy;
        for (int v=(int)y0;v<y1 && v<(int)g->bitmap.rows;v++) for (int u=(int)x0;u<x1 && u<(int)g->bitmap.width;u++) {
            double part=(fmin(x1,u+1)-fmax(x0,u))*(fmin(y1,v+1)-fmax(y0,v));
            const unsigned char *p=g->bitmap.buffer+v*g->bitmap.pitch+u*4;
            for (int c=0;c<4;c++) sum[c]+=part*p[c];
            area+=part;
        }
        unsigned char *q=out+(y*w+x)*4;
        double alpha=area>0 ? sum[3]/area:0;    // FreeType multiplies the colours by alpha, the shader does not expect that
        for (int c=0;c<3;c++) q[c]=sum[3]>0 ? (unsigned char)lround(fmin(255,255*sum[2-c]/sum[3])):0;
        q[3]=(unsigned char)lround(alpha);
    }
    return (Glyph){w,h,(int)lround(g->bitmap_left*shrink),(int)lround(g->bitmap_top*shrink),
                   (int)lround((g->bitmap.width+2*g->bitmap_left)*shrink/scale),out};
}
char *read_document(const char *name) {
    if (strchr(name,'/')) return NULL;
    int dir=open("/home/pacific/Documents",O_DIRECTORY|O_RDONLY);
    if (dir<0) return NULL;
    int fd=openat(dir,name,O_NOFOLLOW|O_RDONLY);
    close(dir);
    if (fd<0) return NULL;
    char *text=calloc(262145,1);
    if (text && read(fd,text,262144)<0) { free(text); text=NULL; }
    close(fd);
    return text;
}

// JPEG or PNG pixels, never larger than 24 megapixels. A thumbnail may use the reduced sizes of JPEG.
static unsigned char *decode_image(FILE *file, int *w, int *h, int least_w, int least_h) {
    unsigned char *data=NULL;
    int first=fgetc(file);
    if (first==0xff) {
        fseek(file,0,SEEK_END);
        long length=ftell(file);
        rewind(file);
        if (length<=0 || length>32*1024*1024) return NULL;
        unsigned char *bytes=malloc(length);
        if (!bytes || fread(bytes,1,length,file)!=(size_t)length) {
            free(bytes); return NULL;
        }
        tjhandle decoder=tj3Init(TJINIT_DECOMPRESS);
        if (decoder && tj3Set(decoder,TJPARAM_SAVEMARKERS,2)==0 && tj3DecompressHeader(decoder,bytes,length)==0 &&
            (*w=tj3Get(decoder,TJPARAM_JPEGWIDTH))>0 && (*h=tj3Get(decoder,TJPARAM_JPEGHEIGHT))>0 &&
            *w<=8192 && *h<=8192 && (uint64_t)*w*(*h)<=24000000) {
            int divisor=1;
            if (least_w) while (divisor<8 && *w/(2*divisor)>=least_w && *h/(2*divisor)>=least_h) divisor*=2;
            int x=(*w+divisor-1)/divisor,y=(*h+divisor-1)/divisor;
            unsigned char *profile=NULL;
            size_t size=0;
            if (tj3GetICCProfile(decoder,NULL,&size)==0 && size && size<=MAX_PROFILE_BYTES)
                tj3GetICCProfile(decoder,&profile,&size);
            if (tj3SetScalingFactor(decoder,(tjscalingfactor){1,divisor})==0) {
                tj3Set(decoder,TJPARAM_FASTDCT,1);
                data=malloc((size_t)x*y*4);
                if (data && tj3Decompress8(decoder,bytes,length,data,0,TJPF_RGBA)!=0) {
                    free(data);data=NULL;
                }
                to_srgb(data,(size_t)x*y,profile,size);
            }
            tj3Free(profile);
            *w=x; *h=y;
        }
        if (decoder) tj3Destroy(decoder);
        free(bytes);
    } else if (first==0x89) {
        rewind(file);
        data=tagged_png(file,w,h);
        if (data) return data;
        rewind(file);
        png_image image={.version=PNG_IMAGE_VERSION};
        if (png_image_begin_read_from_stdio(&image,file) && image.width<=8192 && image.height<=8192 && (uint64_t)image.width*image.height<=24000000) {
            *w=image.width;*h=image.height;image.format=PNG_FORMAT_RGBA;
            data=malloc(PNG_IMAGE_SIZE(image));
            if (data && !png_image_finish_read(&image,NULL,data,0,NULL)) {free(data);data=NULL;}
        }
        png_image_free(&image);
    }
    return data;
}
// Average every source pixel that a target pixel covers.
static unsigned char *reduce(unsigned char *data, int w, int h, int tw, int th) {
    unsigned char *out=malloc((size_t)tw*th*4);
    for (int y=0;out && y<th;y++) {
        int y0=(int64_t)y*h/th,y1=(int64_t)(y+1)*h/th;
        if (y1<=y0) y1=y0+1;
        for (int x=0;x<tw;x++) {
            int x0=(int64_t)x*w/tw,x1=(int64_t)(x+1)*w/tw;
            if (x1<=x0) x1=x0+1;
            uint32_t sum[4]={0},n=(uint32_t)(x1-x0)*(y1-y0);
            for (int v=y0;v<y1;v++) for (int u=x0;u<x1;u++)
                for (int k=0;k<4;k++) sum[k]+=data[((size_t)v*w+u)*4+k];
            for (int k=0;k<4;k++) out[((size_t)y*tw+x)*4+k]=sum[k]/n;
        }
    }
    free(data);
    return out;
}
unsigned char *photo(const char *path, int limit, int *w, int *h) {
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    FILE *file=fd<0 ? NULL:fdopen(fd,"rb");
    if (!file) { if (fd>=0) close(fd); return NULL; }
    unsigned char *data=decode_image(file,w,h,0,0);
    fclose(file);
    int edge=*w>*h ? *w:*h;
    if (!data || edge<=limit) return data;
    int tw=(int64_t)*w*limit/edge,th=(int64_t)*h*limit/edge;
    if (tw<1) tw=1;
    if (th<1) th=1;
    data=reduce(data,*w,*h,tw,th);
    *w=tw; *h=th;
    return data;
}

// A finished picture of Preview, straight from the shared memory into the bound texture. w and h: the texture's size before, or 0.
int upload_frame(const char *path, int *w, int *h) {
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    struct stat info;
    if (fd<0) return 0;
    int ok=0;
    if (!fstat(fd,&info) && S_ISREG(info.st_mode) && info.st_size>16 && info.st_size<=INT64_C(16)+4*INT64_C(16384)*16384) {
        unsigned char *data=mmap(NULL,info.st_size,PROT_READ,MAP_PRIVATE,fd,0);
        if (data!=MAP_FAILED) {
            uint32_t head[4];
            GLint most=0;
            memcpy(head,data,16);
            glGetIntegerv(GL_MAX_TEXTURE_SIZE,&most);
            if (!memcmp(head,"PXF1",4) && head[1] && head[2] && head[1]<=(uint32_t)most && head[2]<=(uint32_t)most &&
                16+4*(int64_t)head[1]*head[2]==info.st_size) {
                // The same texture again while the size stays: the card needs no new memory for each step of a slider.
                if (*w==(int)head[1] && *h==(int)head[2]) glTexSubImage2D(GL_TEXTURE_2D,0,0,0,head[1],head[2],GL_RGBA,GL_UNSIGNED_BYTE,data+16);
                else glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA8,head[1],head[2],0,GL_RGBA,GL_UNSIGNED_BYTE,data+16);
                glGenerateMipmap(GL_TEXTURE_2D);
                *w=head[1]; *h=head[2]; ok=1;
            }
            munmap(data,info.st_size);
        }
    }
    close(fd);
    return ok;
}

// The native namespace contains a numbered read-only image library.
unsigned char *picture(int index, int *w, int *h, int thumbnail, int fd) {
    char path[64];
    snprintf(path,sizeof path,"/run/desktop/art/%d",index);
    FILE *file=index>=120 ? (fd<0 ? NULL:fdopen(fd,"rb")) : fopen(path,"rb");
    if (!file && fd>=0) close(fd);
    if (!file) return NULL;
    unsigned char *data=decode_image(file,w,h,thumbnail ? 236:0,133);
    fclose(file);
    if (!thumbnail || !data) return data;
    int tw=236, th=133;
    if (index>=120) {
        float scale=fminf(156.f/(*w),156.f/(*h));
        tw=fmaxf(1,roundf(scale*(*w)));th=fmaxf(1,roundf(scale*(*h)));
    }
    uint32_t *tile=malloc(tw*th*4);
    if (tile) {
        float scale=fminf((float)*w/tw,(float)*h/th);
        for (int y=0;y<th;y++) for (int x=0;x<tw;x++) {
            int ox=(*w-tw*scale)/2+(x+.5f)*scale;
            int oy=(*h-th*scale)/2+(y+.5f)*scale;
            // Average a small footprint to avoid aliasing fine wallpaper detail.
            int radius=scale>2.0f ? (int)(scale/2.0f):0;
            int rgb[3]={0}, n=0;
            for (int v=oy-radius; v<=oy+radius; v++) for (int u=ox-radius;u<=ox+radius;u++) {
                if (v<0||v>=*h||u<0||u>=*w) continue;
                unsigned char *sample=&data[(v*(*w)+u)*4];
                for (int k=0;k<3;k++) rgb[k]+=sample[k];
                n++;
            }
            tile[y*tw+x]=n? (uint32_t)(rgb[0]/n) | ((uint32_t)(rgb[1]/n)<<8) |
                       ((uint32_t)(rgb[2]/n)<<16) | 0xff000000 : 0;
        }
    }
    free(data);
    if (index>=120) {*w=tw;*h=th;}
    return (unsigned char*)tile;
}

// Captures start at the bottom row. Decoded images start at the top.
int write_png(const char *folder,const char *filename,const unsigned char *data,int w,int h,int bottom_up) {
    if (strchr(folder,'/') || folder[0]=='.' || strchr(filename,'/') || filename[0]=='.') return 0;
    int root=open("/run/native-data",O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW);
    if (root<0) return 0;
    // Native's clipboard keeps its pictures in a folder of its own, made when it is first needed.
    if (!strcmp(folder,"Clipboard")) mkdirat(root,folder,0700);
    int dir=openat(root,folder,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW);
    close(root);
    if (dir<0) return 0;
    int fd=openat(dir,filename,O_EXCL|O_WRONLY|O_NOFOLLOW|O_CLOEXEC|O_CREAT,0600);
    if (fd<0) {close(dir);return 0;}
    int saved=0;
    FILE *out=fdopen(fd,"wb");
    if (out) {
        png_image image={.version=PNG_IMAGE_VERSION,.format=PNG_FORMAT_RGBA,.width=w,.height=h};
        image.flags=PNG_IMAGE_FLAG_FAST;
        saved=png_image_write_to_stdio(&image,out,0,data,bottom_up ? -4*w:4*w,NULL);
        if (saved && !bottom_up && ftell(out)>64*1024*1024) saved=0;
        png_image_free(&image);
        if (fclose(out)) saved=0;
    } else close(fd);
    if (!saved) unlinkat(dir,filename,0);
    close(dir);
    return saved;
}

// Every request first forces a fresh draw. Swift checks the new order before invoking a control.
#include "../../ControlChannel.h"
#include <sys/socket.h>
#include <sys/un.h>
int publish_controls(const void *bytes, long size, uint64_t frame) {
    const struct sockaddr_un addr={.sun_family=AF_UNIX,.sun_path="/run/controls"};
    if (size<1 || size>65535) return 0;
    if (controls<0) {
        int kind=frame ? SOCK_SEQPACKET:SOCK_DGRAM;
        int fd=socket(AF_UNIX,kind|SOCK_CLOEXEC|SOCK_NONBLOCK,0);
        if (fd<0) return 0;
        if (connect(fd,(const struct sockaddr *)&addr,sizeof addr)<0) {close(fd);return 0;}
        controls=fd;
        if (frame) action_fd=fd;
    }
    if (!frame) return send(controls,bytes,size,MSG_NOSIGNAL)==size;
    if (action_fd<0) return 0;
    struct iovec parts[]={{&frame,sizeof frame},{(void *)bytes,(size_t)size}};
    struct msghdr message={.msg_iov=parts,.msg_iovlen=2};
    return sendmsg(action_fd,&message,MSG_NOSIGNAL)==(ssize_t)sizeof frame+size;
}
void control_reply(int accepted) {
    unsigned char answer=accepted!=0;
    if (action_fd>=0) send(action_fd,&answer,1,MSG_NOSIGNAL);
}
int control_request(uint64_t frame) {
    ControlPress request;
    if (action_fd<0) return -1;
    ssize_t n=recv(action_fd,&request,sizeof request,MSG_TRUNC|MSG_DONTWAIT);
    if (n<0) return -1;
    uint64_t now=control_time();
    if (n==sizeof request && keyboard_here && frame && request.frame==frame &&
        request.deadline>=now && request.deadline<=now+500 && request.slot<128) return (int)request.slot;
    control_reply(0);
    return -1;
}
