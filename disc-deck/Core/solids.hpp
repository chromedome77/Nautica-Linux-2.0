#pragma once
#include "device.h"
#include <glm/glm.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>
using namespace glm; using V = vec3;
struct Vertex { V p, n; vec2 uv; float node, material, solid; };
struct Mesh {
    bool software = false;
    std::vector<Vertex> v; Solid s{}; int id = 0;
    V turn(V q) const { return s.axis == 1 ? V(q.x, q.z, -q.y) : s.axis == 2 ? V(q.z, q.y, -q.x) : s.axis == 3 ? V(-q.x, q.y, -q.z) : s.axis == 4 ? V(-q.z, q.y, q.x) : q; }
    void put(V p, V n, vec2 uv) { v.push_back({turn(p)+V(s.x, s.y, s.z), turn(n), uv, float(s.node), float(s.material), float(id)}); }
    void quad(V a, V b, V c, V d, V na, V nb, V nc, V nd) { auto t = [&](V p, V n) { put(p, n, vec2(p)); }; t(a, na); t(b, nb); t(c, nc); t(a, na); t(c, nc); t(d, nd); }
    // Rounded rectangle, counterclockwise. The same number of points for every size, so that two outlines can be joined.
    std::vector<vec2> outline(vec2 mid, float w, float h, float r, std::vector<vec2> *normals = nullptr) {
        const int N = software ? 2 : 12; std::vector<vec2> o; r = clamp(r, .001f, std::min(w, h)/2);
        for (int q = 0; q < 4; q++) for (int i = 0; i <= N; i++) {
            float a = (q+float(i)/N)*1.57079633f; vec2 n(cos(a), sin(a)), c((q == 0 || q == 3 ? 1 : -1)*(w/2-r), (q < 2 ? 1 : -1)*(h/2-r));
            o.push_back(mid+c+n*r); if (normals) normals->push_back(n);
        }
        return o;
    }
    void band(const std::vector<vec2> &a, float za, const std::vector<vec2> &b, float zb, const std::vector<vec2> &n, V na, V nb) { // na,nb: share of the outline's normal, 0, share of z
        for (size_t i = 0, m = a.size(); i < m; i++) { size_t j = (i+1)%m; auto N = [&](size_t k, V s) { return normalize(V(n[k]*s.x, s.z)); };
            quad(V(a[i], za), V(a[j], za), V(b[j], zb), V(b[i], zb), N(i, na), N(j, na), N(j, nb), N(i, nb)); }
    }
    void rim(vec2 mid, float w, float h, float r, float z0, float z1, float bevel, bool inside) { // wall and rounded edge; ends at the outline of the top face
        const int K = software ? 1 : 5; std::vector<vec2> n; float s = inside ? 1 : -1; auto base = outline(mid, w, h, r, &n); V side(inside ? -1 : 1, 0, 0); if (inside) for (auto &q : n) q = q;
        band(base, z0, base, z1-bevel, n, side, side); auto prev = base; float zp = z1-bevel; V np = side;
        for (int k = 1; k <= K && bevel > 0; k++) { float a = k*1.57079633f/K, in = bevel*(1-cos(a)), z = z1-bevel+bevel*sin(a);
            auto next = outline(mid, w+2*s*in, h+2*s*in, std::max(r+s*in, .001f)); V nn(side.x*cos(a), 0, sin(a)); band(prev, zp, next, z, n, np, nn); prev = next; zp = z; np = nn; }
    }
    void fan(vec2 mid, const std::vector<vec2> &o, float z, float up) { V n(0, 0, up); for (size_t i = 0; i < o.size(); i++) { auto a = o[i], b = o[(i+1)%o.size()]; put(V(mid, z), n, mid); put(V(a, z), n, a); put(V(b, z), n, b); } }
    struct Loop { std::vector<vec2> p, n, mid, miter; std::vector<float> r; // r < 0: a corner that can be moved by any amount
        vec2 in(size_t i, float by) const { return r[i] < 0 || by <= r[i] ? p[i]-n[i]*by : mid[i]-miter[i]*(by-r[i]); } }; // points with outward normals, counterclockwise outside, clockwise for holes
    Loop round(const float *c, int k, bool hole) { Loop o; float area = 0; std::vector<V> q; for (int i = 0; i < k; i++) q.push_back({c[3*i], c[3*i+1], c[3*i+2]});
        for (int i = 0; i < k; i++) area += q[i].x*q[(i+1)%k].y-q[(i+1)%k].x*q[i].y; if ((area > 0) == hole) std::reverse(q.begin(), q.end());
        for (int i = 0; i < k; i++) { vec2 b(q[i]), d0 = normalize(b-vec2(q[(i+k-1)%k])), d1 = normalize(vec2(q[(i+1)%k])-b), n0(d0.y, -d0.x), n1(d1.y, -d1.x); float turn = atan2(d0.x*d1.y-d0.y*d1.x, dot(d0, d1)), r = q[i].z, cut = r*fabs(tan(turn/2)); vec2 mid = b-d0*cut-n0*(turn > 0 ? r : -r);
            vec2 m = normalize(n0+n1); float c = std::max(.2f, dot(m, n0)); if (r <= 0 && fabs(turn) < .6f) { o.p.push_back(b); o.n.push_back(m); o.mid.push_back(b); o.miter.push_back(m); o.r.push_back(-1); continue; } // a step of a curve
            int steps = r > 0 ? std::max(2, int(ceil(fabs(turn)/(software ? std::min(.8f, sqrt(1.5f/r)) : std::min(.14f, sqrt(.24f/r)))))) : 1; for (int j = 0; j <= steps; j++) { float a = turn*j/steps; vec2 n(n0.x*cos(a)-n0.y*sin(a), n0.x*sin(a)+n0.y*cos(a)); o.p.push_back(r > 0 ? mid+n*(turn > 0 ? r : -r) : b); o.n.push_back(n); o.mid.push_back(mid); o.miter.push_back(m/c); o.r.push_back(turn > 0 ? r : -1); } } return o; }
    static float cross2(vec2 a, vec2 b) { return a.x*b.y-a.y*b.x; }
    // Holes are joined to the outside by a cut, then ears are clipped.
    static std::vector<std::array<vec2, 3>> fill(std::vector<std::vector<vec2>> l) { for (auto &v : l) { std::vector<vec2> u; for (auto p : v) if (u.empty() || distance(u.back(), p) > 1e-4f) u.push_back(p); while (u.size() > 1 && distance(u.back(), u[0]) <= 1e-4f) u.pop_back(); v = u; } // rounded corners that touch repeat a point
        auto o = l[0]; std::sort(l.begin()+1, l.end(), [](auto &a, auto &b) { auto R = [](auto &v) { float m = -1e9f; for (auto p : v) m = std::max(m, p.x); return m; }; return R(a) > R(b); });
        for (size_t h = 1; h < l.size(); h++) { auto &v = l[h]; size_t m = 0; for (size_t i = 0; i < v.size(); i++) if (v[i].x > v[m].x) m = i; float best = 1e18f; size_t at = 0;
            for (size_t i = 0; i < o.size(); i++) { vec2 d = o[i]-v[m]; float q = dot(d, d); if (q >= best) continue; auto e0 = o[(i+o.size()-1)%o.size()], e1 = o[(i+1)%o.size()]; vec2 w = -d; bool in = cross2(e1-o[i], e0-o[i]) >= 0 ? cross2(e1-o[i], w) >= 0 && cross2(w, e0-o[i]) >= 0 : !(cross2(e0-o[i], w) >= 0 && cross2(w, e1-o[i]) >= 0); if (!in) continue;
                bool free = true; auto hits = [&](const std::vector<vec2> &k) { for (size_t j = 0; j < k.size() && free; j++) { vec2 a = k[j], b = k[(j+1)%k.size()]; if (a == o[i] || b == o[i] || a == v[m] || b == v[m] || a == b) continue; if (cross2(b-a, o[i]-a)*cross2(b-a, v[m]-a) < 0 && cross2(o[i]-v[m], a-v[m])*cross2(o[i]-v[m], b-v[m]) < 0) free = false; } }; hits(o); for (size_t j = h; j < l.size(); j++) hits(l[j]); if (free) { best = q; at = i; } }
            std::vector<vec2> add{o[at]}; for (size_t i = 0; i <= v.size(); i++) add.push_back(v[(m+i)%v.size()]); o.insert(o.begin()+at, add.begin(), add.end()); }
        std::vector<std::array<vec2, 3>> t; std::vector<int> id(o.size()); for (size_t i = 0; i < id.size(); i++) id[i] = int(i); size_t i = 0, idle = 0;
        while (id.size() > 2 && idle < 2*id.size()) { size_t n = id.size(); i %= n; vec2 a = o[id[(i+n-1)%n]], b = o[id[i]], c = o[id[(i+1)%n]]; float s = cross2(b-a, c-b); bool ear = s > 1e-9f, flat = fabs(s) <= 1e-9f;
            for (size_t j = 0; j < n && ear; j++) { vec2 p = o[id[j]]; if (p == a || p == b || p == c) continue; if (cross2(b-a, p-a) >= 0 && cross2(c-b, p-b) >= 0 && cross2(a-c, p-c) >= 0) ear = false; }
            if (ear || flat) { if (ear) t.push_back({a, b, c}); id.erase(id.begin()+i); idle = 0; i = i ? i-1 : 0; } else { i++; idle++; } } return t; }
    void sheet(const float *o, float d, float b) { std::vector<std::vector<vec2>> low, high; int loops = int(*o++); for (int i = 0; i < loops; i++) { int k = int(*o++); auto l = round(o, k, i > 0); o += 3*k; const int K = software ? 1 : 4; auto prev = l.p; float z = d-b; V np(1, 0, 0); band(prev, 0, prev, z, l.n, np, np); low.push_back(prev);
            for (int j = 1; j <= K && b > 0; j++) { float a = j*1.57079633f/K, in = b*(1-cos(a)), z2 = d-b+b*sin(a); auto next = l.p; for (size_t m = 0; m < next.size(); m++) next[m] = l.in(m, in); V nn(cos(a), 0, sin(a)); band(prev, z, next, z2, l.n, np, nn); prev = next; z = z2; np = nn; } high.push_back(prev); }
        for (auto &t : fill(high)) for (auto p : t) put(V(p, d), V(0, 0, 1), p); for (auto &t : fill(low)) for (auto p : t) put(V(p, 0), V(0, 0, -1), p); }
    void add(const Solid &solid, int index, const float *outlines = nullptr) {
        s = solid; id = index; float b = std::min({s.bevel, s.d, s.w/2, s.h/2}); const V up(0, 0, 1);
        if (s.kind == 4) sheet(outlines+int(s.a), s.d, b);
        if (s.kind == 0) { rim(vec2(0), s.w, s.h, s.r, 0, s.d, b, false); fan(vec2(0), outline(vec2(0), s.w-2*b, s.h-2*b, std::max(s.r-b, .001f)), s.d, 1); fan(vec2(0), outline(vec2(0), s.w, s.h, s.r), 0, -1); }
        if (s.kind == 1) { vec2 m(s.a, s.b); std::vector<vec2> n; rim(vec2(0), s.w, s.h, s.r, 0, s.d, b, false); rim(m, s.c, s.e, s.f, 0, s.d, b, true);
            auto o = outline(vec2(0), s.w-2*b, s.h-2*b, std::max(s.r-b, .001f), &n), i = outline(m, s.c+2*b, s.e+2*b, s.f+b); band(o, s.d, i, s.d, n, {0, 0, 1}, {0, 0, 1});
            band(outline(vec2(0), s.w, s.h, s.r), 0, outline(m, s.c, s.e, s.f), 0, n, {0, 0, -1}, {0, 0, -1}); }
        if (s.kind == 2) { const int N = software ? (s.w > 36 ? 48 : s.w > 8 ? 32 : 12) : 128, K = software ? 1 : 6; float R = s.w/2; std::vector<std::array<float, 4>> line; // radius, z, normal out, normal up
            auto arc = [&](float r0, float z0, float from, float sign) { for (int k = 0; k <= K; k++) { float a = k*1.57079633f/K; line.push_back({r0+sign*b*(from ? sin(a) : cos(a)), z0+b*(from ? cos(a) : sin(a)), sign*(from ? sin(a) : cos(a)), from ? cos(a) : sin(a)}); } };
            line.push_back({R, 0, 1, 0}); arc(R-b, s.d-b, 0, 1); line.push_back({R-b, s.d, 0, 1}); line.push_back({s.a > 0 ? s.a+b : 0.f, s.d, 0, 1});
            if (s.a > 0) { arc(s.a+b, s.d-b, 1, -1); line.push_back({s.a, 0, -1, 0}); }
            for (int i = 0; i < N; i++) { float a = i*6.28318531f/N, c = (i+1)*6.28318531f/N; vec2 u(cos(a), sin(a)), w(cos(c), sin(c));
                for (size_t k = 0; k+1 < line.size(); k++) { auto &p = line[k], &q = line[k+1]; auto P = [](vec2 d, auto &l) { return V(d*l[0], l[1]); }; auto M = [](vec2 d, auto &l) { return V(d*l[2], l[3]); };
                    quad(P(u, p), P(w, p), P(w, q), P(u, q), M(u, p), M(w, p), M(w, q), M(u, q)); } }
        }
        if (s.kind == 3) { const int N = software ? 12 : 40; auto at = [&](float t, float off) { float y = (t-.5f)*s.h, z = s.a*(1-4*(t-.5f)*(t-.5f)), k = -8*s.a*(t-.5f)/s.h; vec2 n = normalize(vec2(-k, 1)); return std::pair(vec2(y, z)+n*off, n); };
            for (int i = 0; i < N; i++) for (int side : {0, 1}) { auto [p, n] = at(float(i)/N, side*s.d); auto [q, m] = at(float(i+1)/N, side*s.d); float g = side ? 1 : -1, x = s.w/2; auto T = [](float X, vec2 k) { return V(X, k); };
                quad(T(-x, p), T(x, p), T(x, q), T(-x, q), T(0, n*g), T(0, n*g), T(0, m*g), T(0, m*g));
                auto [p2, _a] = at(float(i)/N, s.d); auto [q2, _b] = at(float(i+1)/N, s.d); auto [p1, _c] = at(float(i)/N, 0); auto [q1, _d] = at(float(i+1)/N, 0); float X = side ? x : -x; V e(side ? 1 : -1, 0, 0);
                quad(T(X, p1), T(X, q1), T(X, q2), T(X, p2), e, e, e, e); } }
    }
};
