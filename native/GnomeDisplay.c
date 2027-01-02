// Read only the virtual monitor created by gnome_desktop.py. Pump PipeWire
// from GTK's main loop so the producer never writes while Cairo is drawing.
#include <pipewire/pipewire.h>
#include <spa/param/video/format-utils.h>
#include <string.h>

static struct pw_loop *loop;
static struct pw_stream *stream;
static struct spa_video_info_raw format;
static unsigned char *image;
static int width, height, changed;

static void video_format(void *data, uint32_t id, const struct spa_pod *param) {
    if (param && id == SPA_PARAM_Format)
        spa_format_video_raw_parse(param, &format);
}

static void video_frame(void *data) {
    struct pw_buffer *item, *last = NULL;
    while ((item = pw_stream_dequeue_buffer(stream))) {
        if (last) pw_stream_queue_buffer(stream, last);
        last = item;
    }
    if (!last) return;
    struct spa_data *plane = last->buffer->datas;
    struct spa_chunk *chunk = plane->chunk;
    if (plane->data && chunk && chunk->size && format.size.width == (unsigned)width &&
        format.size.height == (unsigned)height && chunk->stride >= 4*width &&
        (uint64_t)chunk->offset + (uint64_t)chunk->stride*(height-1) + 4*width <= plane->maxsize) {
        const unsigned char *src = (unsigned char *)plane->data + chunk->offset;
        for (int y=0; y<height; ++y)
            memcpy(image + y*4*width, src + y*chunk->stride, 4*width);
        changed = 1;
    }
    pw_stream_queue_buffer(stream, last);
}

static const struct pw_stream_events events = {
    PW_VERSION_STREAM_EVENTS, .param_changed=video_format, .process=video_frame
};

int monitor_open(uint32_t node, unsigned char *pixels, int w, int h) {
    pw_init(NULL, NULL);
    image=pixels; width=w; height=h;
    loop=pw_loop_new(NULL);
    if (!loop) return -1;
    pw_loop_enter(loop);
    stream=pw_stream_new_simple(loop, "Pacific GNOME display", NULL, &events, NULL);
    if (!stream) return -1;
    uint8_t buf[1024];
    struct spa_pod_builder b=SPA_POD_BUILDER_INIT(buf, sizeof buf);
    const struct spa_pod *desc=spa_pod_builder_add_object(&b,
        SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
        SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
        SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
        SPA_FORMAT_VIDEO_format, SPA_POD_CHOICE_ENUM_Id(3,SPA_VIDEO_FORMAT_BGRx,SPA_VIDEO_FORMAT_BGRx,SPA_VIDEO_FORMAT_BGRA),
        SPA_FORMAT_VIDEO_size, SPA_POD_Rectangle(&SPA_RECTANGLE(w,h)));
    if (pw_stream_connect(stream, PW_DIRECTION_INPUT, node,
            PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS, &desc, 1)<0) return -1;
    return pw_loop_get_fd(loop);
}

int monitor_update(void) {
    changed=0;
    if (pw_loop_iterate(loop, 0)<0) return -1;
    return changed;
}

void monitor_close(void) {
    if (stream) pw_stream_destroy(stream);
    if (loop) {
        pw_loop_leave(loop);
        pw_loop_destroy(loop);
    }
    pw_deinit();
}
