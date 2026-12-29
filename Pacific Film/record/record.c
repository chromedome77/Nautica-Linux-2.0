/* pacific-record: films a screen, on the graphics card from beginning to end.
 *
 * The compositor writes each picture into memory of the card (ext-image-copy-capture with DMA-BUF), Vulkan converts the
 * colours, and the card's video encoder compresses it (Vulkan Video). Only the finished film passes the processor.
 * The same code is meant for NVIDIA, Intel and AMD, because it only speaks Vulkan. There is no way around through the
 * processor on purpose: if the card can't do it, the program says so and ends.
 *
 *   pacific-record [--codec h264|hevc|av1] [--fps N] [--seconds N] [--screen NAME] [--no-cursor] FILE.mp4
 *
 * It ends with Ctrl+C (SIGINT), SIGTERM or after the seconds. One line on stdout says "recording" when the first picture is in. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <gbm.h>
#include <getopt.h>
#include <linux/dma-buf.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <drm_fourcc.h>
#include <libavcodec/avcodec.h>
#include <libavfilter/avfilter.h>
#include <libavfilter/buffersink.h>
#include <libavfilter/buffersrc.h>
#include <libavformat/avformat.h>
#include <libavutil/hwcontext.h>
#include <libavutil/hwcontext_drm.h>
#include <libavutil/opt.h>
#include <libavutil/pixdesc.h>
#include <wayland-client.h>
#include <xf86drm.h>
#include "capture.h"
#include "source.h"
#include "dmabuf.h"

#define BUFFERS 6
#define CLOCK 90000

static const char *unfinished;      /* a film that holds nothing yet, and goes away after a fault */
static void quit(void) { if (unfinished) unlink(unfinished); exit(1); }
static void die(const char *what) { fprintf(stderr,"pacific-record: %s\n",what); quit(); }
static void check(int code, const char *what) {
    if (code >= 0) return;
    char text[AV_ERROR_MAX_STRING_SIZE]; av_strerror(code,text,sizeof text);
    fprintf(stderr,"pacific-record: %s: %s\n",what,text); quit();
}
static int64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec*1000000000LL+t.tv_nsec; }

struct buffer { struct gbm_bo *bo; struct wl_buffer *wl; AVDRMFrameDescriptor drm; volatile int busy; };
struct screen { struct wl_output *wl; char name[64]; struct wl_list link; };
static struct wl_display *display;
static struct wl_list screens;
static struct ext_image_copy_capture_manager_v1 *capture;
static struct ext_output_image_capture_source_manager_v1 *sources;
static struct zwp_linux_dmabuf_v1 *dmabuf;
static struct ext_image_copy_capture_session_v1 *session;
static struct buffer buffers[BUFFERS];
static struct { uint32_t w, h, format, modifiers; uint64_t modifier[128]; dev_t device; int have_device, done, changed, stopped; } want;
static struct { int ready, failed; int64_t time; } shot;
static volatile sig_atomic_t ending;
static void end(int s) { (void)s; ending = 1; }

/* ---- what the compositor offers */
static void out_geometry(void *d, struct wl_output *o, int32_t a, int32_t b, int32_t c, int32_t e, int32_t f, const char *g, const char *h, int32_t i) {}
static void out_mode(void *d, struct wl_output *o, uint32_t a, int32_t b, int32_t c, int32_t e) {}
static void out_done(void *d, struct wl_output *o) {}
static void out_scale(void *d, struct wl_output *o, int32_t a) {}
static void out_name(void *d, struct wl_output *o, const char *name) { snprintf(((struct screen *)d)->name,64,"%s",name); }
static void out_text(void *d, struct wl_output *o, const char *a) {}
static const struct wl_output_listener on_output = {out_geometry,out_mode,out_done,out_scale,out_name,out_text};
static void global(void *d, struct wl_registry *r, uint32_t id, const char *name, uint32_t version) {
    if (!strcmp(name,wl_output_interface.name) && version >= 4) {
        struct screen *s = calloc(1,sizeof *s);
        s->wl = wl_registry_bind(r,id,&wl_output_interface,4);
        wl_output_add_listener(s->wl,&on_output,s);
        wl_list_insert(screens.prev,&s->link);
    } else if (!strcmp(name,ext_image_copy_capture_manager_v1_interface.name)) capture = wl_registry_bind(r,id,&ext_image_copy_capture_manager_v1_interface,1);
    else if (!strcmp(name,ext_output_image_capture_source_manager_v1_interface.name)) sources = wl_registry_bind(r,id,&ext_output_image_capture_source_manager_v1_interface,1);
    else if (!strcmp(name,zwp_linux_dmabuf_v1_interface.name) && version >= 3) dmabuf = wl_registry_bind(r,id,&zwp_linux_dmabuf_v1_interface,3);
}
static void global_gone(void *d, struct wl_registry *r, uint32_t id) {}
static const struct wl_registry_listener on_registry = {global,global_gone};

typedef struct ext_image_copy_capture_session_v1 Session;
static void s_size(void *d, Session *s, uint32_t w, uint32_t h) { if (want.done && (w != want.w || h != want.h)) want.changed = 1; else { want.w = w; want.h = h; } }
static void s_shm(void *d, Session *s, uint32_t f) {}
static void s_device(void *d, Session *s, struct wl_array *a) { if (a->size == sizeof(dev_t)) { memcpy(&want.device,a->data,sizeof(dev_t)); want.have_device = 1; } }
static void s_format(void *d, Session *s, uint32_t format, struct wl_array *a) {
    if (want.done || want.format == DRM_FORMAT_XRGB8888 || (format != DRM_FORMAT_XRGB8888 && format != DRM_FORMAT_ARGB8888)) return;
    want.format = format; want.modifiers = 0;
    uint64_t *m;
    wl_array_for_each(m,a) if (want.modifiers < 128) want.modifier[want.modifiers++] = *m;
}
static void s_done(void *d, Session *s) { want.done = 1; }
static void s_stopped(void *d, Session *s) { want.stopped = 1; }
static const struct ext_image_copy_capture_session_v1_listener on_session = {s_size,s_shm,s_device,s_format,s_done,s_stopped};

typedef struct ext_image_copy_capture_frame_v1 Shot;
static void f_transform(void *d, Shot *f, uint32_t t) {}
static void f_damage(void *d, Shot *f, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void f_time(void *d, Shot *f, uint32_t hi, uint32_t lo, uint32_t ns) { shot.time = (((int64_t)hi<<32)+lo)*1000000000LL+ns; }
static void f_ready(void *d, Shot *f) { shot.ready = 1; }
static void f_failed(void *d, Shot *f, uint32_t why) { shot.failed = 1+why; }
static const struct ext_image_copy_capture_frame_v1_listener on_shot = {f_transform,f_damage,f_time,f_ready,f_failed};

/* ---- memory on the card */
static void forget(struct buffer *b) {
    for (int n = 0; n < b->drm.nb_objects; n++) close(b->drm.objects[n].fd);
    if (b->bo) gbm_bo_destroy(b->bo);
    memset(b,0,sizeof *b);
}
static int describe(struct gbm_device *gbm, struct buffer *b, const uint64_t *modifier, int count) {
    b->bo = gbm_bo_create_with_modifiers2(gbm,want.w,want.h,want.format,modifier,count,GBM_BO_USE_RENDERING);
    if (!b->bo) return 0;
    int planes = gbm_bo_get_plane_count(b->bo);
    b->drm.nb_layers = 1; b->drm.layers[0].format = want.format; b->drm.layers[0].nb_planes = planes;
    for (int n = 0; n < planes; n++) {
        int fd = gbm_bo_get_fd_for_plane(b->bo,n);
        if (fd < 0) { forget(b); return 0; }
        off_t size = lseek(fd,0,SEEK_END);
        b->drm.objects[n] = (AVDRMObjectDescriptor){.fd=fd,.size=size > 0 ? size : 0,.format_modifier=gbm_bo_get_modifier(b->bo)};
        b->drm.layers[0].planes[n] = (AVDRMPlaneDescriptor){.object_index=n,.offset=gbm_bo_get_offset(b->bo,n),.pitch=gbm_bo_get_stride_for_plane(b->bo,n)};
        b->drm.nb_objects = n+1;
    }
    return 1;
}
static AVBufferRef *drm_frames, *vulkan;
static AVFrame *picture(struct buffer *b, void (*done)(void *, uint8_t *)) {
    AVFrame *f = av_frame_alloc();
    f->format = AV_PIX_FMT_DRM_PRIME; f->width = want.w; f->height = want.h;
    f->color_range = AVCOL_RANGE_JPEG; f->colorspace = AVCOL_SPC_RGB; f->color_primaries = AVCOL_PRI_BT709; f->color_trc = AVCOL_TRC_BT709;
    f->hw_frames_ctx = av_buffer_ref(drm_frames);
    f->data[0] = (uint8_t *)&b->drm;
    f->buf[0] = av_buffer_create(f->data[0],sizeof b->drm,done,b,AV_BUFFER_FLAG_READONLY);
    return f;
}
static void nothing(void *opaque, uint8_t *data) {}
/* The desktop names the layouts of its pictures in memory. Vulkan doesn't take all of them, for example compressed ones,
 * and that is different on each card. So each one is tried once, and only those that work are used. */
static void choose_layout(struct gbm_device *gbm, const char *node) {
    AVBufferRef *card = NULL, *mapped = NULL;
    check(av_hwdevice_ctx_create(&card,AV_HWDEVICE_TYPE_DRM,node,NULL,0),"the graphics card could not be opened");
    check(av_hwdevice_ctx_create_derived(&vulkan,AV_HWDEVICE_TYPE_VULKAN,card,0),"this graphics card has no Vulkan driver");
    drm_frames = av_hwframe_ctx_alloc(card);
    AVHWFramesContext *c = (AVHWFramesContext *)drm_frames->data;
    c->format = AV_PIX_FMT_DRM_PRIME; c->sw_format = AV_PIX_FMT_BGR0; c->width = want.w; c->height = want.h;
    check(av_hwframe_ctx_init(drm_frames),"the pictures could not be described");
    check(av_hwframe_ctx_create_derived(&mapped,AV_PIX_FMT_VULKAN,vulkan,drm_frames,AV_HWFRAME_MAP_READ),"Vulkan doesn't take the pictures");
    int level = av_log_get_level(); uint32_t good = 0;
    if (level == AV_LOG_ERROR) av_log_set_level(AV_LOG_QUIET);
    for (uint32_t i = 0; i < want.modifiers; i++) {
        struct buffer b = {0};
        if (want.modifier[i] == DRM_FORMAT_MOD_INVALID || !describe(gbm,&b,&want.modifier[i],1)) continue;
        AVFrame *from = picture(&b,nothing), *to = av_frame_alloc();
        to->format = AV_PIX_FMT_VULKAN; to->hw_frames_ctx = av_buffer_ref(mapped);
        if (av_hwframe_map(to,from,AV_HWFRAME_MAP_READ) >= 0) want.modifier[good++] = want.modifier[i];
        av_frame_free(&to); av_frame_free(&from); forget(&b);
    }
    av_log_set_level(level);
    if (!(want.modifiers = good)) die("Vulkan on this graphics card can't read the desktop's pictures");
    av_buffer_unref(&mapped); av_buffer_unref(&card);
}
static void make_buffers(struct gbm_device *gbm) {
    for (int i = 0; i < BUFFERS; i++) {
        struct buffer *b = &buffers[i];
        if (!describe(gbm,b,want.modifier,want.modifiers)) die("the graphics card gave no memory for the pictures");
        struct zwp_linux_buffer_params_v1 *p = zwp_linux_dmabuf_v1_create_params(dmabuf);
        for (int n = 0; n < b->drm.nb_objects; n++) {
            const AVDRMPlaneDescriptor *at = &b->drm.layers[0].planes[n];
            uint64_t modifier = b->drm.objects[n].format_modifier;
            zwp_linux_buffer_params_v1_add(p,b->drm.objects[n].fd,n,at->offset,at->pitch,modifier>>32,modifier&0xffffffff);
        }
        b->wl = zwp_linux_buffer_params_v1_create_immed(p,want.w,want.h,want.format,0);
        zwp_linux_buffer_params_v1_destroy(p);
    }
}
/* The compositor says "ready" when it has given the order. This waits until the card has carried it out. */
static void settled(struct buffer *b) {
    for (int n = 0; n < b->drm.nb_objects; n++) {
        struct pollfd p = {b->drm.objects[n].fd,POLLIN,0};
        while (poll(&p,1,1000) < 0 && errno == EINTR) {}
    }
}
static void unused(void *opaque, uint8_t *data) { ((struct buffer *)opaque)->busy = 0; }

/* ---- the film */
static AVFilterContext *in, *out;
static AVCodecContext *encoder;
static AVFormatContext *film;
static AVStream *track;
static int64_t pictures, bytes;

static void drain(int flush) {
    AVFrame *f = av_frame_alloc();
    AVPacket *p = av_packet_alloc();
    for (;;) {
        int got = av_buffersink_get_frame(out,f);
        if (got == AVERROR(EAGAIN) || got == AVERROR_EOF) { if (flush) avcodec_send_frame(encoder,NULL); break; }
        check(got,"the colours could not be converted");
        f->pict_type = AV_PICTURE_TYPE_NONE;
        check(avcodec_send_frame(encoder,f),"the encoder took no picture");
        av_frame_unref(f);
    }
    for (int got; (got = avcodec_receive_packet(encoder,p)) != AVERROR(EAGAIN) && got != AVERROR_EOF;) {
        check(got,"the encoder failed");
        bytes += p->size;
        av_packet_rescale_ts(p,encoder->time_base,track->time_base);
        p->stream_index = track->index;
        check(av_interleaved_write_frame(film,p),"the film could not be written");
        unfinished = NULL;
    }
    av_packet_free(&p); av_frame_free(&f);
}
/* All parts work on the same Vulkan device, so that a picture never has to leave it. */
static AVFilterContext *stage(AVFilterGraph *graph, const char *filter, const char *options, const char *problem) {
    AVFilterContext *c = avfilter_graph_alloc_filter(graph,avfilter_get_by_name(filter),filter);
    if (!c) die(problem);
    c->hw_device_ctx = av_buffer_ref(vulkan);
    check(avfilter_init_str(c,options),problem);
    return c;
}
static void open_film(const char *file, const char *codec, int fps) {
    AVFilterGraph *graph = avfilter_graph_alloc();
    in = avfilter_graph_alloc_filter(graph,avfilter_get_by_name("buffer"),"in");
    AVBufferSrcParameters *p = av_buffersrc_parameters_alloc();
    p->format = AV_PIX_FMT_DRM_PRIME; p->width = want.w; p->height = want.h; p->hw_frames_ctx = drm_frames;
    p->time_base = (AVRational){1,CLOCK}; p->frame_rate = (AVRational){fps,1}; p->color_range = AVCOL_RANGE_JPEG; p->color_space = AVCOL_SPC_RGB;
    check(av_buffersrc_parameters_set(in,p),"the pictures could not be read"); av_free(p);
    check(avfilter_init_str(in,NULL),"the pictures could not be read");
    char size[256]; snprintf(size,sizeof size,"w=%u:h=%u:format=nv12:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:"
        "upscaler=none:downscaler=none:dithering=none:tonemapping=clip:peak_detect=0",want.w&~1u,want.h&~1u);
    AVFilterContext *map = stage(graph,"hwmap","mode=read","Vulkan doesn't take the pictures");
    AVFilterContext *own = stage(graph,"scale_vulkan","format=bgra","Vulkan can't read the pictures");      /* a copy in a layout that the converter takes */
    AVFilterContext *scale = stage(graph,"libplacebo",size,"Vulkan can't convert the colours");
    out = stage(graph,"buffersink",NULL,"no memory");
    check(avfilter_link(in,0,map,0),"link"); check(avfilter_link(map,0,own,0),"link"); check(avfilter_link(own,0,scale,0),"link"); check(avfilter_link(scale,0,out,0),"link");
    check(avfilter_graph_config(graph,NULL),"this graphics card can't take over the pictures");
    char name[32]; snprintf(name,sizeof name,"%s_vulkan",codec);
    const AVCodec *k = avcodec_find_encoder_by_name(name);
    if (!k) die("this codec is not known. Use h264, hevc or av1");
    encoder = avcodec_alloc_context3(k);
    encoder->width = want.w&~1u; encoder->height = want.h&~1u; encoder->pix_fmt = AV_PIX_FMT_VULKAN;
    encoder->time_base = (AVRational){1,CLOCK}; encoder->framerate = (AVRational){fps,1};
    encoder->gop_size = fps*2; encoder->max_b_frames = 0;
    encoder->color_range = AVCOL_RANGE_MPEG; encoder->colorspace = AVCOL_SPC_BT709; encoder->color_primaries = AVCOL_PRI_BT709; encoder->color_trc = AVCOL_TRC_BT709;
    encoder->hw_frames_ctx = av_buffer_ref(av_buffersink_get_hw_frames_ctx(out));
    check(avformat_alloc_output_context2(&film,NULL,"mp4",file),"the film could not be made");
    if (film->oformat->flags&AVFMT_GLOBALHEADER) encoder->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    AVDictionary *o = NULL;
    if (strcmp(codec,"av1")) av_dict_set(&o,"qp","22",0);
    av_dict_set(&o,"async_depth","2",0);
    check(avcodec_open2(encoder,k,&o),"this graphics card has no such video encoder"); av_dict_free(&o);
    track = avformat_new_stream(film,NULL);
    check(avcodec_parameters_from_context(track->codecpar,encoder),"no memory");
    track->time_base = encoder->time_base; track->avg_frame_rate = encoder->framerate;
    if (!strcmp(codec,"hevc")) track->codecpar->codec_tag = MKTAG('h','v','c','1');
    check(avio_open(&film->pb,file,AVIO_FLAG_WRITE),file);
    unfinished = file;
    AVDictionary *m = NULL; av_dict_set(&m,"movflags","hybrid_fragmented",0);   /* readable even if the power fails */
    check(avformat_write_header(film,&m),"the film could not be begun"); av_dict_free(&m);
}
static void add(struct buffer *b, int64_t at) {
    AVFrame *f = picture(b,unused);
    f->pts = at;
    b->busy = 1;
    check(av_buffersrc_add_frame(in,f),"the picture was not taken"); av_frame_free(&f);
    pictures++;
    drain(0);
}

/* Waits for the compositor, at most until the time; keeps an eye on Ctrl+C. */
static int events(int64_t until) {
    while (wl_display_prepare_read(display)) if (wl_display_dispatch_pending(display) < 0) return -1; else return 0;
    wl_display_flush(display);
    int64_t left = (until-now())/1000000;
    struct pollfd p = {wl_display_get_fd(display),POLLIN,0};
    int got = poll(&p,1,left < 0 ? 0 : left > 200 ? 200 : (int)left);
    if (got > 0) { if (wl_display_read_events(display) < 0) return -1; } else wl_display_cancel_read(display);
    return wl_display_dispatch_pending(display) < 0 ? -1 : 0;
}

int main(int argc, char **argv) {
    const char *codec = "h264", *screen = NULL; int fps = 60, cursor = 1; double seconds = 0;
    static const struct option words[] = {{"codec",1,0,'c'},{"fps",1,0,'f'},{"seconds",1,0,'s'},{"screen",1,0,'o'},{"no-cursor",0,0,'n'},{0}};
    for (int c; (c = getopt_long(argc,argv,"",words,NULL)) != -1;) switch (c) {
        case 'c': codec = optarg; break;
        case 'f': fps = atoi(optarg); break;
        case 's': seconds = atof(optarg); break;
        case 'o': screen = optarg; break;
        case 'n': cursor = 0; break;
        default: return 2;
    }
    if (optind != argc-1 || fps < 1 || fps > 240) { fprintf(stderr,"Usage: pacific-record [--codec h264|hevc|av1] [--fps N] [--seconds N] [--screen NAME] [--no-cursor] FILE.mp4\n"); return 2; }
    av_log_set_level(getenv("PACIFIC_RECORD_DEBUG") ? AV_LOG_VERBOSE : AV_LOG_ERROR);
    struct sigaction a = {.sa_handler = end}; sigaction(SIGINT,&a,NULL); sigaction(SIGTERM,&a,NULL);
    signal(SIGPIPE,SIG_IGN); umask(077);

    wl_list_init(&screens);
    if (!(display = wl_display_connect(NULL))) die("no desktop found");
    wl_registry_add_listener(wl_display_get_registry(display),&on_registry,NULL);
    wl_display_roundtrip(display); wl_display_roundtrip(display);
    if (!capture || !sources || !dmabuf) die("this desktop doesn't let its screen be recorded on the graphics card");
    struct screen *s, *chosen = NULL;
    wl_list_for_each(s,&screens,link) if (!chosen && (!screen || !strcmp(screen,s->name))) chosen = s;
    if (!chosen) die("there is no such screen");
    session = ext_image_copy_capture_manager_v1_create_session(capture,ext_output_image_capture_source_manager_v1_create_source(sources,chosen->wl),
        cursor ? EXT_IMAGE_COPY_CAPTURE_MANAGER_V1_OPTIONS_PAINT_CURSORS : 0);
    ext_image_copy_capture_session_v1_add_listener(session,&on_session,NULL);
    while (!want.done && !want.stopped && wl_display_dispatch(display) >= 0) {}
    if (!want.done) die("the screen can't be recorded");
    if (!want.have_device || !want.modifiers) die("this desktop draws on the processor, so there is nothing on the graphics card to record");
    drmDevice *card;
    if (drmGetDeviceFromDevId(want.device,0,&card) || !(card->available_nodes&(1<<DRM_NODE_RENDER))) die("the desktop's graphics card was not found");
    const char *node = card->nodes[DRM_NODE_RENDER];
    int fd = open(node,O_RDWR|O_CLOEXEC);
    struct gbm_device *gbm = fd < 0 ? NULL : gbm_create_device(fd);
    if (!gbm) die("the graphics card could not be opened");
    choose_layout(gbm,node);
    make_buffers(gbm);
    open_film(argv[optind],codec,fps);

    int64_t first = 0, last = -1, step = 1000000000LL/fps, next = now(), stop = 0, late = 0;
    struct buffer *b = NULL; Shot *frame = NULL;
    while (!ending && !want.stopped && !want.changed) {
        if (stop && now() >= stop) break;
        if (!frame && now() >= next) {                          /* the next picture: it comes when something on the screen changes */
            b = NULL;
            for (int i = 0; i < BUFFERS && !b; i++) if (!buffers[i].busy) b = &buffers[i];
            if (b) {
                memset(&shot,0,sizeof shot);
                frame = ext_image_copy_capture_session_v1_create_frame(session);
                ext_image_copy_capture_frame_v1_add_listener(frame,&on_shot,NULL);
                ext_image_copy_capture_frame_v1_attach_buffer(frame,b->wl);
                ext_image_copy_capture_frame_v1_damage_buffer(frame,0,0,want.w,want.h);
                ext_image_copy_capture_frame_v1_capture(frame);
            } else { late++; next = now()+step/4; }
        }
        if (events(frame ? now()+200000000LL : next) < 0) { fprintf(stderr,"pacific-record: the desktop has ended\n"); break; }
        if (!frame || (!shot.ready && !shot.failed)) continue;
        ext_image_copy_capture_frame_v1_destroy(frame); frame = NULL;
        if (shot.failed) { if (++late > 100) die("the screen gives no pictures"); next = now()+step; continue; }
        settled(b);
        if (!first) {
            first = shot.time; if (seconds > 0) stop = now()+(int64_t)(seconds*1e9);
            printf("recording %ux%u %s\n",want.w,want.h,codec); fflush(stdout);
        }
        int64_t at = av_rescale(shot.time-first,CLOCK,1000000000);
        if (at <= last) at = last+1;
        add(b,at); last = at;
        next += step; if (next < now()-step) next = now();
    }
    if (pictures) {     /* the last picture lasts until the end */
        check(av_buffersrc_add_frame(in,NULL),"the film could not be finished");
        drain(1);
        check(av_write_trailer(film),"the film could not be finished");
    }
    avio_closep(&film->pb);
    if (!pictures) die("nothing was recorded");
    struct rusage u; getrusage(RUSAGE_SELF,&u);
    double busy = u.ru_utime.tv_sec+u.ru_stime.tv_sec+(u.ru_utime.tv_usec+u.ru_stime.tv_usec)/1e6;
    printf("saved %lld pictures, %.1f seconds, %.1f MB, %lld late, %.2f seconds of processor\n",(long long)pictures,last/(double)CLOCK,bytes/1e6,(long long)late,busy);
    if (want.changed) fprintf(stderr,"pacific-record: the size of the screen changed, so the recording ended\n");
    return 0;
}
