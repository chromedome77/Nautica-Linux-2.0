#include "tone.h"
#include <algorithm>
#include <cmath>
#include <complex>
#include <vector>
namespace {
constexpr double RATE = 48000, PI = 3.14159265358979;
struct Biquad { double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, z[2][2] = {};
    void set(double B0, double B1, double B2, double A0, double A1, double A2) { b0 = B0/A0; b1 = B1/A0; b2 = B2/A0; a1 = A1/A0; a2 = A2/A0; }
    void shelf(double hz, double dB, bool high) { double A = pow(10, dB/40), w = 2*PI*hz/RATE, c = cos(w), s = sin(w)*sqrt(2)/2*2*sqrt(A), k = high ? -1 : 1; // Audio EQ Cookbook, slope 1
        set(A*(A+1-k*(A-1)*c+s), k*2*A*(A-1-k*(A+1)*c), A*(A+1-k*(A-1)*c-s), A+1+k*(A-1)*c+s, -k*2*(A-1+k*(A+1)*c), A+1+k*(A-1)*c-s); }
    void cut(double hz, bool high) { double w = 2*PI*hz/RATE, c = cos(w), a = sin(w)*sqrt(.5), g = high ? 1+c : 1-c; set(g/2, high ? -g : g, g/2, 1+a, -2*c, 1-a); }
    float run(int ch, double x) { auto &s = z[ch]; double y = b0*x+s[0]; s[0] = b1*x-a1*y+s[1]; s[1] = b2*x-a2*y; return float(y); } };
}
struct Tone { Sound now{}; Biquad bass, treble, loudLow, loudHigh, low, high, tape; };
Tone *toneCreate(void) { return new Tone; }
void toneFree(Tone *t) { delete t; }
void toneRun(Tone *t, Sound to, float *s, int n) {
    auto &a = t->now; auto glide = [&](float &v, float w) { v += (w-v)*.35f; if (std::fabs(w-v) < .004f) v = w; }; glide(a.balance, to.balance); glide(a.bass, to.bass); glide(a.treble, to.treble); glide(a.loud, to.loud);
    auto swap = [](float &v, float w, Biquad &f, bool high) { if (v == w) return; v = w; if (w > 0) f.cut(w, high); }; swap(a.low, to.low, t->low, true); swap(a.high, to.high, t->high, false); if (a.tape != to.tape) { a.tape = to.tape; t->tape.shelf(1736, -4.7, true); } // 120/70 µs: 4.7 dB around 1736 Hz
    if (!a.balance && !a.bass && !a.treble && !a.loud && !a.low && !a.high && !a.tape) return;
    if (a.bass) t->bass.shelf(110, a.bass, false); if (a.treble) t->treble.shelf(6000, a.treble, true); if (a.loud) { t->loudLow.shelf(90, a.loud, false); t->loudHigh.shelf(9000, a.loud*.45, true); }
    float gain[2] = {std::min(1.f, 1-a.balance), std::min(1.f, 1+a.balance)};
    for (int i = 0; i < n; i++) for (int c = 0; c < 2; c++) { float x = s[2*i+c]*gain[c]; if (a.tape == 1) x = t->tape.run(c, x); if (a.tape == 2) x = std::tanh(1.8f*x)/1.5f; if (a.bass) x = t->bass.run(c, x); if (a.treble) x = t->treble.run(c, x);
        if (a.loud) x = t->loudHigh.run(c, t->loudLow.run(c, x)); if (a.low) x = t->low.run(c, x); if (a.high) x = t->high.run(c, x); float m = std::fabs(x); s[2*i+c] = m > .85f ? std::copysign(.85f+.15f*std::tanh((m-.85f)/.15f), x) : x; } // boosted peaks bend instead of breaking
}
void toneBands(const float *in, int n, float low, float high, float *out, int count) {
    std::vector<std::complex<float>> v(n); for (int i = 0, j = 0; i < n; i++) { v[j] = in[i]*(.5f-.5f*std::cos(float(2*PI*i/n))); int m = n>>1; while (m >= 1 && j & m) { j ^= m; m >>= 1; } j |= m; }
    for (int k = 2; k <= n; k *= 2) { auto w = std::polar(1.f, float(-2*PI/k)); for (int i = 0; i < n; i += k) { std::complex<float> q = 1; for (int j = 0; j < k/2; j++, q *= w) { auto a = v[i+j], b = v[i+j+k/2]*q; v[i+j] = a+b; v[i+j+k/2] = a-b; } } }
    for (int b = 0; b < count; b++) { double f0 = low*std::pow(double(high/low), double(b)/count), f1 = low*std::pow(double(high/low), double(b+1)/count), x0 = f0*n/RATE+.5, x1 = f1*n/RATE+.5; /* bin i reaches from i-.5 to i+.5 */ double e = 0; for (int i = std::max(1, int(x0)); i <= int(x1) && i < n/2; i++) e += std::norm(v[i])*std::clamp(std::min(x1, i+1.)-std::max(x0, double(i)), 0., 1.); // a bin counts by the part that lies in the band
        out[b] = float(10*std::log10(e*16/(double(n)*n)/1.5+1e-12)); } // Hann window: a sine spreads over three bins
}
