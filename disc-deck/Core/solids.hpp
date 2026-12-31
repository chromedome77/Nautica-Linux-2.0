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
    std::vector<Vertex> v; Solid s{}; int id = 0;
    V turn(V q) const { return s.axis == 1 ? V(q.x, q.z, -q.y) : s.axis == 2 ? V(q.z, q.y, -q.x) : q; }
    void put(V p, V n, vec2 uv) { v.push_back({turn(p)+V(s.x, s.y, s.z), turn(n), uv, float(s.node), float(s.material), float(id)}); }
    void quad(V a, V b, V c, V d, V na, V nb, V nc, V nd) { auto t = [&](V p, V n) { put(p, n, vec2(p)); }; t(a, na); t(b, nb); t(c, nc); t(a, na); t(c, nc); t(d, nd); }
    // Rounded rectangle, counterclockwise. The same number of points for every size, so that two outlines can be joined.
    static std::vector<vec2> outline(vec2 mid, float w, float h, float r, std::vector<vec2> *normals = nullptr) {
        constexpr int N = 12; std::vector<vec2> o; r = clamp(r, .001f, std::min(w, h)/2);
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
        constexpr int K = 5; std::vector<vec2> n; float s = inside ? 1 : -1; auto base = outline(mid, w, h, r, &n); V side(inside ? -1 : 1, 0, 0); if (inside) for (auto &q : n) q = q;
        band(base, z0, base, z1-bevel, n, side, side); auto prev = base; float zp = z1-bevel; V np = side;
        for (int k = 1; k <= K && bevel > 0; k++) { float a = k*1.57079633f/K, in = bevel*(1-cos(a)), z = z1-bevel+bevel*sin(a);
            auto next = outline(mid, w+2*s*in, h+2*s*in, std::max(r+s*in, .001f)); V nn(side.x*cos(a), 0, sin(a)); band(prev, zp, next, z, n, np, nn); prev = next; zp = z; np = nn; }
    }
    void fan(vec2 mid, const std::vector<vec2> &o, float z, float up) { V n(0, 0, up); for (size_t i = 0; i < o.size(); i++) { auto a = o[i], b = o[(i+1)%o.size()]; put(V(mid, z), n, mid); put(V(a, z), n, a); put(V(b, z), n, b); } }
    void add(const Solid &solid, int index) {
        s = solid; id = index; float b = std::min({s.bevel, s.d, s.w/2, s.h/2}); const V up(0, 0, 1);
        if (s.kind == 0) { rim(vec2(0), s.w, s.h, s.r, 0, s.d, b, false); fan(vec2(0), outline(vec2(0), s.w-2*b, s.h-2*b, std::max(s.r-b, .001f)), s.d, 1); fan(vec2(0), outline(vec2(0), s.w, s.h, s.r), 0, -1); }
        if (s.kind == 1) { vec2 m(s.a, s.b); std::vector<vec2> n; rim(vec2(0), s.w, s.h, s.r, 0, s.d, b, false); rim(m, s.c, s.e, s.f, 0, s.d, b, true);
            auto o = outline(vec2(0), s.w-2*b, s.h-2*b, std::max(s.r-b, .001f), &n), i = outline(m, s.c+2*b, s.e+2*b, s.f+b); band(o, s.d, i, s.d, n, {0, 0, 1}, {0, 0, 1});
            band(outline(vec2(0), s.w, s.h, s.r), 0, outline(m, s.c, s.e, s.f), 0, n, {0, 0, -1}, {0, 0, -1}); }
        if (s.kind == 2) { constexpr int N = 128; float R = s.w/2; std::vector<std::array<float, 4>> line; // radius, z, normal out, normal up
            auto arc = [&](float r0, float z0, float from, float sign) { for (int k = 0; k <= 6; k++) { float a = k*1.57079633f/6; line.push_back({r0+sign*b*(from ? sin(a) : cos(a)), z0+b*(from ? cos(a) : sin(a)), sign*(from ? sin(a) : cos(a)), from ? cos(a) : sin(a)}); } };
            line.push_back({R, 0, 1, 0}); arc(R-b, s.d-b, 0, 1); line.push_back({R-b, s.d, 0, 1}); line.push_back({s.a > 0 ? s.a+b : 0.f, s.d, 0, 1});
            if (s.a > 0) { arc(s.a+b, s.d-b, 1, -1); line.push_back({s.a, 0, -1, 0}); }
            for (int i = 0; i < N; i++) { float a = i*6.28318531f/N, c = (i+1)*6.28318531f/N; vec2 u(cos(a), sin(a)), w(cos(c), sin(c));
                for (size_t k = 0; k+1 < line.size(); k++) { auto &p = line[k], &q = line[k+1]; auto P = [](vec2 d, auto &l) { return V(d*l[0], l[1]); }; auto M = [](vec2 d, auto &l) { return V(d*l[2], l[3]); };
                    quad(P(u, p), P(w, p), P(w, q), P(u, q), M(u, p), M(w, p), M(w, q), M(u, q)); } }
        }
        if (s.kind == 3) { constexpr int N = 40; auto at = [&](float t, float off) { float y = (t-.5f)*s.h, z = s.a*(1-4*(t-.5f)*(t-.5f)), k = -8*s.a*(t-.5f)/s.h; vec2 n = normalize(vec2(-k, 1)); return std::pair(vec2(y, z)+n*off, n); };
            for (int i = 0; i < N; i++) for (int side : {0, 1}) { auto [p, n] = at(float(i)/N, side*s.d); auto [q, m] = at(float(i+1)/N, side*s.d); float g = side ? 1 : -1, x = s.w/2; auto T = [](float X, vec2 k) { return V(X, k); };
                quad(T(-x, p), T(x, p), T(x, q), T(-x, q), T(0, n*g), T(0, n*g), T(0, m*g), T(0, m*g));
                auto [p2, _a] = at(float(i)/N, s.d); auto [q2, _b] = at(float(i+1)/N, s.d); auto [p1, _c] = at(float(i)/N, 0); auto [q1, _d] = at(float(i+1)/N, 0); float X = side ? x : -x; V e(side ? 1 : -1, 0, 0);
                quad(T(X, p1), T(X, q1), T(X, q2), T(X, p2), e, e, e, e); } }
    }
};
