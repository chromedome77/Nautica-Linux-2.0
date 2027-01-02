// The worker inherits one seekable file on stdin. Publish metadata only with usable PCM.
#include <mpg123.h>
#include <soxr.h>
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <memory>
#include <unistd.h>

static bool send(const void *data, size_t bytes) {
    auto p = static_cast<const char *>(data);
    while (bytes) {
        auto sent = write(STDOUT_FILENO, p, bytes);
        if (sent <= 0) return false;
        p += sent;
        bytes -= sent;
    }
    return true;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    std::unique_ptr<mpg123_handle,decltype(&mpg123_delete)> handle(mpg123_new(nullptr,nullptr),mpg123_delete);
    auto m = handle.get();
    if (!m || mpg123_param(m,MPG123_ADD_FLAGS,MPG123_QUIET|MPG123_SKIP_ID3V2|MPG123_NO_FRANKENSTEIN|MPG123_FORCE_FLOAT,0)
        || mpg123_param(m,MPG123_PREFRAMES,8,0) || mpg123_open_fd(m,STDIN_FILENO)) return 1;
    long rate, delay = -1;
    int channels, encoding;
    mpg123_frameinfo info;
    if (mpg123_getformat(m,&rate,&channels,&encoding) || mpg123_info(m,&info) || info.layer != 3
        || rate < 8000 || rate > 48000 || (channels != 1 && channels != 2) || encoding != MPG123_ENC_FLOAT_32) return 1;
    // Untagged VBR can be reported as CBR with a wildly inaccurate length.
    mpg123_getstate(m,MPG123_ENC_DELAY,&delay,nullptr);
    if (delay < 0 && mpg123_scan(m)) return 1;
    auto length = mpg123_length(m);
    if (length <= 0 || length > INT64_MAX/48000) return 1;
    auto duration = length*1000/rate;
    auto ms = std::clamp(std::strtol(argv[1],nullptr,10),0L,std::max(0L,duration-50));
    // Prime the sample-rate converter on its original phase before a seek.
    auto origin = std::max(0L, ms/40*40-40);
    auto first = origin*rate/1000;
    if (first && mpg123_seek(m,first,SEEK_SET) != first) return 1;
    size_t discard = ms*48 - origin*48;
    auto io = soxr_io_spec(SOXR_FLOAT32_I,SOXR_INT16_I);
    io.flags = SOXR_NO_DITHER;
    soxr_error_t error = nullptr;
    std::unique_ptr<soxr,decltype(&soxr_delete)> convert(soxr_create(rate,48000,2,&error,&io,nullptr,nullptr),soxr_delete);
    if (error || !convert) return 1;
    float input[2304];
    int16_t output[4096];
    bool published = false;
    int status;
    do {
        size_t bytes = 0;
        status = mpg123_read(m,reinterpret_cast<unsigned char *>(input),1152*channels*sizeof(float),&bytes);
        if ((status != MPG123_OK && status != MPG123_DONE) || bytes % (channels*sizeof(float))) return 1;
        size_t frames = bytes/(channels*sizeof(float));
        if (channels == 1)
            for (size_t i=frames; i--;) input[2*i+1] = input[2*i] = input[i]*0.70710678f;
        size_t pos = 0;
        while (pos < frames || status == MPG123_DONE) {
            size_t used = 0, made = 0;
            bool flush = pos == frames;
            if (soxr_process(convert.get(),flush ? nullptr : input+2*pos,frames-pos,&used,output,2048,&made)) return 1;
            if (!used && !made) {
                if (!flush) return 1;
                break;
            }
            pos += used;
            auto skip = std::min(discard,made);
            discard -= skip;
            if (skip == made) continue;
            if (!published) {
                const int64_t header[] = {duration,ms,channels};
                if (!send(header,sizeof header)) return 1;
                published = true;
            }
            if (!send(output+skip*2,(made-skip)*4)) return 1;
        }
    } while (status == MPG123_OK);
    return !published;
}
