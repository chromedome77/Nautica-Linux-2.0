// The broker owns presentation time. Keep the VA surface referenced until its ACK.
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/hwcontext_vaapi.h>
#include <va/va_drm.h>
#include <va/va_drmcommon.h>
#include <drm_fourcc.h>
}
#include <charconv>
#include <cstring>
#include <endian.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

static bool number(const char *s, uint32_t &value) {
    auto end = s + strlen(s);
    auto parsed = std::from_chars(s,end,value);
    return parsed.ec == std::errc{} && parsed.ptr == end;
}

static int readInput(void *, uint8_t *dst, int length) {
    auto n = read(STDIN_FILENO,dst,length);
    return n < 0 ? AVERROR(errno) : n ? int(n) : AVERROR_EOF;
}

static int64_t seekInput(void *size, int64_t offset, int mode) {
    mode &= ~AVSEEK_FORCE;
    if (mode == AVSEEK_SIZE) return *static_cast<int64_t *>(size);
    auto pos = lseek(STDIN_FILENO,offset,mode);
    return pos < 0 ? AVERROR(errno) : pos;
}

static bool identity(const uint8_t *data, size_t size) {
    constexpr int32_t plain[] = {1<<16,0,0,0,1<<16,0,0,0,1<<30};
    return size == sizeof plain && !memcmp(data,plain,size);
}

static bool square(AVRational ratio) {
    return ratio.num == 0 || (ratio.num > 0 && ratio.num == ratio.den);
}

static bool supported(const AVStream *s) {
    auto p = s->codecpar;
    auto side = [p](AVPacketSideDataType type) {
        return av_packet_side_data_get(p->coded_side_data,p->nb_coded_side_data,type);
    };
    auto matrix = side(AV_PKT_DATA_DISPLAYMATRIX);
    return !(s->disposition & (AV_DISPOSITION_STILL_IMAGE|AV_DISPOSITION_DEPENDENT|AV_DISPOSITION_MULTILAYER))
        && (!matrix || identity(matrix->data,matrix->size))
        && !side(AV_PKT_DATA_SPHERICAL) && !side(AV_PKT_DATA_STEREO3D)
        && !side(AV_PKT_DATA_DOVI_CONF) && !side(AV_PKT_DATA_MASTERING_DISPLAY_METADATA)
        && square(s->sample_aspect_ratio) && square(p->sample_aspect_ratio)
        && (p->field_order == AV_FIELD_UNKNOWN || p->field_order == AV_FIELD_PROGRESSIVE)
        && p->bits_per_raw_sample <= 8 && s->time_base.num > 0 && s->time_base.den > 0;
}

static const char *decoder(AVCodecID id) {
    switch (id) {
    case AV_CODEC_ID_H264: return "h264";
    case AV_CODEC_ID_HEVC: return "hevc";
    case AV_CODEC_ID_VP9: return "vp9";
    case AV_CODEC_ID_AV1: return "av1";
    default: return nullptr;
    }
}

static AVPixelFormat hardware(AVCodecContext *ctx, const AVPixelFormat *formats) {
    if (ctx->sw_pix_fmt != AV_PIX_FMT_YUV420P && ctx->sw_pix_fmt != AV_PIX_FMT_YUVJ420P
        && ctx->sw_pix_fmt != AV_PIX_FMT_NV12) return AV_PIX_FMT_NONE;
    for (; *formats != AV_PIX_FMT_NONE; ++formats)
        if (*formats == AV_PIX_FMT_VAAPI) return *formats;
    return AV_PIX_FMT_NONE;
}

static bool transmit(uint32_t (&header)[16], const VADRMPRIMESurfaceDescriptor &d) {
    if (d.fourcc != VA_FOURCC_NV12 || d.num_layers != 2 || !d.num_objects || d.num_objects > 4
        || d.width < header[1] || d.height < header[2]
        || d.layers[0].drm_format != DRM_FORMAT_R8
        || (d.layers[1].drm_format != DRM_FORMAT_GR88 && d.layers[1].drm_format != DRM_FORMAT_RG88)) return false;
    header[13] = d.layers[1].drm_format == DRM_FORMAT_RG88;
    int fds[2];
    for (int i=0; i<2; ++i) {
        auto &plane = d.layers[i];
        if (plane.num_planes != 1 || plane.object_index[0] >= d.num_objects || plane.pitch[0] < header[1]) return false;
        auto &object = d.objects[plane.object_index[0]];
        if (object.fd < 0) return false;
        fds[i] = object.fd;
        auto out = header + 5 + 4*i;
        out[0] = plane.pitch[0];
        out[1] = plane.offset[0];
        out[2] = uint32_t(object.drm_format_modifier);
        out[3] = uint32_t(object.drm_format_modifier >> 32);
    }
    for (auto &field : header) field = htole32(field);
    iovec body{header,sizeof header};
    alignas(cmsghdr) char control[CMSG_SPACE(sizeof fds)]{};
    msghdr msg{};
    msg.msg_iov = &body;
    msg.msg_iovlen = 1;
    msg.msg_control = control;
    msg.msg_controllen = sizeof control;
    auto c = CMSG_FIRSTHDR(&msg);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof fds);
    memcpy(CMSG_DATA(c),fds,sizeof fds);
    return sendmsg(STDOUT_FILENO,&msg,MSG_NOSIGNAL) == sizeof header;
}

static bool publish(VADisplay display, AVFrame *frame, uint32_t pts) {
    auto matrix = av_frame_get_side_data(frame,AV_FRAME_DATA_DISPLAYMATRIX);
    if (frame->format != AV_PIX_FMT_VAAPI || !frame->hw_frames_ctx
        || frame->width <= 0 || frame->height <= 0 || (frame->width | frame->height) & 1
        || frame->crop_left || frame->crop_top || frame->crop_right || frame->crop_bottom
        || frame->flags & (AV_FRAME_FLAG_CORRUPT|AV_FRAME_FLAG_INTERLACED) || frame->decode_error_flags
        || !square(frame->sample_aspect_ratio) || (matrix && !identity(matrix->data,matrix->size))
        || av_frame_get_side_data(frame,AV_FRAME_DATA_SPHERICAL)
        || av_frame_get_side_data(frame,AV_FRAME_DATA_STEREO3D)
        || av_frame_get_side_data(frame,AV_FRAME_DATA_MASTERING_DISPLAY_METADATA)
        || frame->color_trc == AVCOL_TRC_SMPTE2084 || frame->color_trc == AVCOL_TRC_ARIB_STD_B67
        || frame->color_primaries == AVCOL_PRI_BT2020) return false;
    uint32_t header[16]{pts,uint32_t(frame->width),uint32_t(frame->height)};
    switch (frame->colorspace) {
    case AVCOL_SPC_BT709: header[3] = 1; break;
    case AVCOL_SPC_BT470BG: case AVCOL_SPC_SMPTE170M: break;
    case AVCOL_SPC_UNSPECIFIED: header[3] = frame->height > 576 || frame->width >= 1280; break;
    default: return false;
    }
    header[4] = frame->color_range == AVCOL_RANGE_JPEG;
    auto surface = VASurfaceID(uintptr_t(frame->data[3]));
    VADRMPRIMESurfaceDescriptor d{};
    if (vaSyncSurface(display,surface) != VA_STATUS_SUCCESS
        || vaExportSurfaceHandle(display,surface,VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME_2,
            VA_EXPORT_SURFACE_READ_ONLY|VA_EXPORT_SURFACE_SEPARATE_LAYERS,&d) != VA_STATUS_SUCCESS) return false;
    bool sent = transmit(header,d);
    for (unsigned i=0; i<d.num_objects && i<4; ++i) close(d.objects[i].fd);
    char ack;
    return sent && recv(STDOUT_FILENO,&ack,1,MSG_TRUNC) == 1 && ack == 'a';
}

struct Player {
    int64_t size = 0, origin = AV_NOPTS_VALUE;
    AVIOContext *io = nullptr;
    AVFormatContext *file = nullptr;
    AVStream *video = nullptr;
    AVPacket *packet = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    AVCodecContext *codec = nullptr;
    int drm = -1;
    VADisplay display = nullptr;

    ~Player() {
        av_frame_free(&frame);
        av_packet_free(&packet);
        avcodec_free_context(&codec);
        if (display) vaTerminate(display);
        if (drm >= 0) close(drm);
        avformat_close_input(&file);
        if (io) av_freep(&io->buffer);
        avio_context_free(&io);
    }

    void start(AVStream *s, int64_t pts) {
        if (pts == AV_NOPTS_VALUE) return;
        auto time = av_rescale_q(pts,s->time_base,video->time_base);
        if (origin == AV_NOPTS_VALUE || time < origin) origin = time;
    }

    bool openInput(uint32_t offset) {
        struct stat st{};
        if (!packet || !frame || fstat(STDIN_FILENO,&st) || !S_ISREG(st.st_mode)
            || st.st_size <= 0 || lseek(STDIN_FILENO,0,SEEK_SET)) return false;
        size = st.st_size;
        constexpr int length = 65536;
        auto buf = static_cast<uint8_t *>(av_malloc(length));
        if (!buf) return false;
        io = avio_alloc_context(buf,length,0,&size,readInput,nullptr,seekInput);
        if (!io) { av_free(buf); return false; }
        file = avformat_alloc_context();
        if (!file) return false;
        file->pb = io;
        file->flags |= AVFMT_FLAG_CUSTOM_IO;
        file->max_streams = 64;
        file->format_whitelist = av_strdup("mov,matroska");
        file->protocol_whitelist = av_strdup("fd");
        file->io_open = [](AVFormatContext *,AVIOContext **,const char *,int,AVDictionary **) { return AVERROR(EPERM); };
        if (!file->format_whitelist || !file->protocol_whitelist
            || avformat_open_input(&file,nullptr,nullptr,nullptr) < 0) return false;
        for (unsigned i=0; i<file->nb_streams; ++i) {
            auto s = file->streams[i];
            if (s->codecpar->codec_type == AVMEDIA_TYPE_VIDEO && !(s->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
                if (video || !supported(s) || !decoder(s->codecpar->codec_id)) return false;
                video = s;
            }
        }
        if (!video) return false;
        // Read through the first video packet without software probing. Matroska
        // often has no stream start times, MP4 can have nonzero edit offsets.
        do {
            av_packet_unref(packet);
            if (av_read_frame(file,packet) < 0) return false;
            auto s = file->streams[packet->stream_index];
            if (s == video || s->codecpar->codec_type == AVMEDIA_TYPE_AUDIO)
                start(s,s->start_time == AV_NOPTS_VALUE ? packet->pts : s->start_time);
        } while (packet->stream_index != video->index);
        for (unsigned i=0; i<file->nb_streams; ++i) {
            auto s = file->streams[i];
            if (s->codecpar->codec_type == AVMEDIA_TYPE_AUDIO) start(s,s->start_time);
            if (s != video) s->discard = AVDISCARD_ALL;
        }
        if (origin == AV_NOPTS_VALUE) return false;
        if (!offset) return true;
        av_packet_unref(packet);
        auto delta = av_rescale_q(offset,{1,1000},video->time_base);
        return delta >= 0 && origin <= INT64_MAX-delta
            && av_seek_frame(file,video->index,origin+delta,AVSEEK_FLAG_BACKWARD) >= 0;
    }

    bool openDevice(const char *node) {
        drm = open(node,O_RDWR|O_CLOEXEC|O_NOFOLLOW);
        if (drm < 0 || !(display = vaGetDisplayDRM(drm))) return false;
        int major, minor;
        if (vaInitialize(display,&major,&minor) != VA_STATUS_SUCCESS) return false;
        auto dec = avcodec_find_decoder_by_name(decoder(video->codecpar->codec_id));
        if (!dec || !(codec = avcodec_alloc_context3(dec))
            || avcodec_parameters_to_context(codec,video->codecpar) < 0) return false;
        codec->hw_device_ctx = av_hwdevice_ctx_alloc(AV_HWDEVICE_TYPE_VAAPI);
        if (!codec->hw_device_ctx) return false;
        auto dev = reinterpret_cast<AVHWDeviceContext *>(codec->hw_device_ctx->data);
        static_cast<AVVAAPIDeviceContext *>(dev->hwctx)->display = display;
        if (av_hwdevice_ctx_init(codec->hw_device_ctx) < 0) return false;
        codec->pkt_timebase = video->time_base;
        codec->get_format = hardware;
        codec->thread_count = 1;
        codec->max_pixels = 8192*4320;
        codec->err_recognition = AV_EF_EXPLODE;
        return avcodec_open2(codec,dec,nullptr) >= 0;
    }

    bool play(uint32_t offset) {
        int64_t last = -1;
        for (;;) {
            int ret = 0;
            if (!packet->size) {
                while ((ret = av_read_frame(file,packet)) >= 0 && packet->stream_index != video->index)
                    av_packet_unref(packet);
                if (ret < 0 && (ret != AVERROR_EOF || io->error < 0)) return false;
            }
            if (packet->flags & AV_PKT_FLAG_CORRUPT || avcodec_send_packet(codec,ret < 0 ? nullptr : packet) < 0) return false;
            av_packet_unref(packet);
            for (;;) {
                int result = avcodec_receive_frame(codec,frame);
                if (result == AVERROR_EOF) return last >= 0;
                if (result == AVERROR(EAGAIN)) break;
                if (result < 0) return false;
                auto pts = frame->best_effort_timestamp;
                if (pts == AV_NOPTS_VALUE || (origin < 0 && pts > INT64_MAX+origin)) return false;
                if (pts < origin) continue;
                auto ms = av_rescale_q(pts-origin,video->time_base,{1,1000});
                if (ms < 0 || ms > UINT32_MAX || ms < last) return false;
                if (ms < offset) continue;
                if (!publish(display,frame,uint32_t(ms))) return false;
                last = ms;
            }
        }
    }
};

int main(int argc, char **argv) {
    constexpr char prefix[] = "/dev/dri/renderD";
    uint32_t index, offset;
    int type;
    socklen_t len = sizeof type;
    if (argc != 3 || strncmp(argv[1],prefix,sizeof prefix-1)
        || !number(argv[1]+sizeof prefix-1,index) || index < 128 || !number(argv[2],offset)
        || getsockopt(STDOUT_FILENO,SOL_SOCKET,SO_TYPE,&type,&len) || type != SOCK_SEQPACKET
        || getsockopt(STDOUT_FILENO,SOL_SOCKET,SO_DOMAIN,&type,&len) || type != AF_UNIX) return 1;
    av_log_set_level(AV_LOG_QUIET);
    Player player;
    return !(player.openInput(offset) && player.openDevice(argv[1]) && player.play(offset));
}
