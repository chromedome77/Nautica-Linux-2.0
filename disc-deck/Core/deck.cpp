#include "deck.h"
#include <atomic>
#include <cerrno>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <csignal>
#include <condition_variable>
#include <fcntl.h>
#include <memory>
#include <mutex>
#include <pulse/error.h>
#include <pulse/simple.h>
#include <spawn.h>
#include <string>
#include <sys/wait.h>
#include <thread>
#include <vector>
#include <unistd.h>
extern char **environ;
constexpr long RING = 32768, LOOK = 4096;
struct Deck {
    std::thread work; std::mutex lock; std::condition_variable wake; std::atomic<bool> quit{false}, hold{false}; std::atomic<int> state{0}; std::atomic<float> volume{.6f}, level{0}; std::atomic<double> time{0};
    Sound sound{}; std::vector<float> ring = std::vector<float>(2*RING); long heard = 0; // guarded by lock
    void end() { { std::lock_guard g(lock); quit = true; } wake.notify_all(); if (work.joinable()) work.join(); quit = false; level = 0; }
    void run(std::string path, double from) {
        int p[2]; if (pipe2(p, O_CLOEXEC)) { state = 4; return; }
        posix_spawn_file_actions_t a; posix_spawn_file_actions_init(&a); posix_spawn_file_actions_adddup2(&a, p[1], 1); posix_spawn_file_actions_addopen(&a, 0, "/dev/null", O_RDONLY, 0); posix_spawn_file_actions_addopen(&a, 2, "/dev/null", O_WRONLY, 0);
        std::string at = std::to_string(from), in = "file:"+path; const char *argv[] = {"ffmpeg", "-nostdin", "-v", "error", "-protocol_whitelist", "file,pipe", "-ss", at.c_str(), "-i", in.c_str(), "-vn", "-f", "s16le", "-ar", "48000", "-ac", "2", "pipe:1", nullptr};
        pid_t child = 0; int bad = posix_spawn(&child, "/usr/bin/ffmpeg", &a, nullptr, const_cast<char **>(argv), environ); posix_spawn_file_actions_destroy(&a); close(p[1]); if (bad) { close(p[0]); state = 4; return; }
        pa_sample_spec spec{PA_SAMPLE_S16LE, 48000, 2}; pa_buffer_attr room{uint32_t(-1), 48000*4/12, uint32_t(-1), uint32_t(-1), uint32_t(-1)}; int e = 0; auto out = pa_simple_new(nullptr, program_invocation_short_name, PA_STREAM_PLAYBACK, nullptr, "Music", &spec, nullptr, &room, &e);
        std::unique_ptr<Tone, void (*)(Tone *)> tone(toneCreate(), toneFree); { std::lock_guard g(lock); std::fill(ring.begin(), ring.end(), 0.f); heard = 0; }
        long frames = 0; bool ended = false; float gain = volume; int16_t b[2048]; float f[2048]; size_t have = 0; if (!out) state = 5;
        while (out && !quit) {
            if (hold) { pa_simple_flush(out, &e); level = 0; std::unique_lock g(lock); wake.wait(g, [&] { return quit || !hold; }); continue; }
            ssize_t n = read(p[0], reinterpret_cast<char *>(b)+have, sizeof b-have); if (n < 0 && errno == EINTR) continue; if (n <= 0) { ended = true; break; } have += size_t(n); size_t k = have/4; if (!k) continue;
            for (size_t i = 0; i < 2*k; i++) f[i] = b[i]/32768.f; Sound want; { std::lock_guard g(lock); want = sound; } toneRun(tone.get(), want, f, int(k)); { std::lock_guard g(lock); for (size_t i = 0; i < 2*k; i++) ring[size_t(2*frames+long(i))%ring.size()] = f[i]; }
            float loud = volume, top = 0; int16_t o[2048]; for (size_t i = 0; i < k; i++) { gain += (loud-gain)*.002f; for (int c = 0; c < 2; c++) { float s = f[2*i+c]; top = std::max(top, std::fabs(s)); o[2*i+c] = int16_t(std::lround(std::clamp(s*gain*gain*32768.f, -32768.f, 32767.f))); } } // squared, so that the knob feels even to the ear
            if (pa_simple_write(out, o, k*4, &e) < 0) { state = 4; break; } have -= k*4; if (have) memmove(b, b+2*k, have); frames += long(k); auto late = pa_simple_get_latency(out, &e); time = std::max(from, from+frames/48000.-(late == pa_usec_t(-1) ? 0 : late/1e6)); level = std::max(top, level*.86f); { std::lock_guard g(lock); heard = std::max(0L, frames-(late == pa_usec_t(-1) ? 0 : long(late*.048))); }
        }
        close(p[0]); kill(child, SIGKILL); int status; while (waitpid(child, &status, 0) < 0 && errno == EINTR) {}
        if (out) { if (ended && !quit) pa_simple_drain(out, &e); pa_simple_free(out); } level = 0; if (ended && !quit) state = frames ? 3 : 4;
    }
};
Deck *deckCreate(void) { signal(SIGPIPE, SIG_IGN); return new Deck; }
void deckPlay(Deck *d, const char *path, double from) { d->end(); d->hold = false; d->time = from; d->state = 1; d->work = std::thread(&Deck::run, d, std::string(path), std::max(0., from)); }
void deckPause(Deck *d, int on) { if (d->state != 1 && d->state != 2) return; { std::lock_guard g(d->lock); d->hold = on; } d->state = on ? 2 : 1; d->wake.notify_all(); }
void deckStop(Deck *d) { d->end(); d->state = 0; d->time = 0; }
void deckVolume(Deck *d, float v) { d->volume = std::fmin(std::fmax(v, 0.f), 1.f); }
void deckSound(Deck *d, Sound s) { std::lock_guard g(d->lock); d->sound = s; }
int deckScope(Deck *d, float *bands, int count, float sides[2]) { if (d->state != 1) return 0; std::vector<float> m(LOOK); double e[2] = {}; { std::lock_guard g(d->lock); for (long i = 0; i < LOOK; i++) { long at = d->heard-LOOK+i; if (at < 0) continue; float l = d->ring[size_t(2*at)%d->ring.size()], r = d->ring[size_t(2*at+1)%d->ring.size()]; m[size_t(i)] = (l+r)/2; if (i >= LOOK/2) { e[0] += l*l; e[1] += r*r; } } }
    toneBands(m.data(), LOOK, 50, 16000, bands, count); for (int c = 0; c < 2; c++) sides[c] = float(10*std::log10(e[c]/(LOOK/2)+1e-12)); return 1; }
double deckTime(Deck *d) { return d->time; }
float deckLevel(Deck *d) { return d->level; }
int deckState(Deck *d) { return d->state; }
void deckFree(Deck *d) { d->end(); delete d; }
