// Renders one device: solids with physically based materials, one movable light with soft shadows, lettering as textures, clear parts last.
// The straight 2D view is the same scene through a parallel projection.
#include "solids.hpp"
#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <cairo.h>
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <array>
#include <cstring>
#include <fstream>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
static std::string failure;
namespace {
constexpr int MOST = 64, LIGHTS = 64;
struct Context {
    EGLDisplay d = EGL_NO_DISPLAY; EGLContext c = EGL_NO_CONTEXT;
    bool start(EGLDisplay display) {
        if (!display || !eglInitialize(display, nullptr, nullptr)) return false;
        eglBindAPI(EGL_OPENGL_API); const EGLint want[] = {EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE}; EGLConfig cfg; EGLint n = 0;
        if (!eglChooseConfig(display, want, &cfg, 1, &n) || !n) return false;
        const EGLint v[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3, EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
        c = eglCreateContext(display, cfg, EGL_NO_CONTEXT, v); d = display; return c && eglMakeCurrent(d, 0, 0, c);
    }
    Context() {
        auto open = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT"); auto list = (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT"); EGLDeviceEXT all[16]; EGLint n = 0;
        if (open && list && !getenv("RELIEF_SOFTWARE") && list(16, all, &n)) for (int i = 0; i < n; i++) if (start(open(EGL_PLATFORM_DEVICE_EXT, all[i], nullptr))) return;
        if (open && start(open(EGL_PLATFORM_SURFACELESS_MESA, nullptr, nullptr))) return;
        throw std::runtime_error("OpenGL 3.3 is not available");
    }
    ~Context() { eglMakeCurrent(d, 0, 0, 0); eglDestroyContext(d, c); eglTerminate(d); }
};
GLuint compile(const std::string &folder) {
    GLuint id = glCreateProgram(); char log[4096] = {}; int ok;
    for (auto [kind, file] : {std::pair(GL_VERTEX_SHADER, "/solid.vert"), std::pair(GL_FRAGMENT_SHADER, "/solid.frag")}) {
        std::ifstream in(folder+file); if (!in) throw std::runtime_error("Missing "+folder+file); std::stringstream all; all << in.rdbuf(); auto text = all.str(); auto p = text.c_str();
        GLuint s = glCreateShader(kind); glShaderSource(s, 1, &p, nullptr); glCompileShader(s); glGetShaderiv(s, GL_COMPILE_STATUS, &ok); if (!ok) { glGetShaderInfoLog(s, sizeof log, nullptr, log); throw std::runtime_error(log); } glAttachShader(id, s); glDeleteShader(s); }
    glLinkProgram(id); glGetProgramiv(id, GL_LINK_STATUS, &ok); if (!ok) { glGetProgramInfoLog(id, sizeof log, nullptr, log); throw std::runtime_error(log); } return id;
}
struct Batch { GLuint vao = 0, buffer = 0; int count = 0;
    void load(const std::vector<Vertex> &v) {
        if (!vao) { glGenVertexArrays(1, &vao); glGenBuffers(1, &buffer); } glBindVertexArray(vao); glBindBuffer(GL_ARRAY_BUFFER, buffer); count = int(v.size()); glBufferData(GL_ARRAY_BUFFER, count*sizeof(Vertex), v.data(), GL_DYNAMIC_DRAW);
        const int sizes[] = {3, 3, 2, 3}; size_t at = 0; for (int i = 0; i < 4; i++) { glEnableVertexAttribArray(i); glVertexAttribPointer(i, sizes[i], GL_FLOAT, GL_FALSE, sizeof(Vertex), (void *)(at*4)); at += sizes[i]; } }
    void draw() { if (count) { glBindVertexArray(vao); glDrawArrays(GL_TRIANGLES, 0, count); } } };
struct Words { Label l{}; std::string text; GLuint tex = 0; Batch at; bool stale = true;
    void paint() { // white letters on nothing, 8 pixels per unit, with smaller copies for the distance
        constexpr float K = 8; int w = std::clamp(int(l.w*K), 1, 4096), h = std::clamp(int(l.h*K), 1, 4096); auto s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h); auto c = cairo_create(s);
        cairo_select_font_face(c, "Inter", CAIRO_FONT_SLANT_NORMAL, l.weight >= 600 ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL); cairo_set_font_size(c, l.size*K/.727f); cairo_set_source_rgb(c, 1, 1, 1); // Inter's capitals are .727 of its size
        cairo_text_extents_t e; cairo_text_extents(c, text.c_str(), &e); float x = l.align < 0 ? 0 : l.align > 0 ? w-e.x_advance : (w-e.x_advance)/2, fit = e.x_advance > w ? w/e.x_advance : 1; if (fit < 1) { x = 0; cairo_scale(c, fit, 1); }
        cairo_move_to(c, x, h/2.+l.size*K/2); cairo_show_text(c, text.c_str()); cairo_surface_flush(s);
        if (!tex) glGenTextures(1, &tex); glBindTexture(GL_TEXTURE_2D, tex); glPixelStorei(GL_UNPACK_ROW_LENGTH, cairo_image_surface_get_stride(s)/4); glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_BGRA, GL_UNSIGNED_BYTE, cairo_image_surface_get_data(s)); glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        glGenerateMipmap(GL_TEXTURE_2D); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR); glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, 8); for (auto d : {GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T}) glTexParameteri(GL_TEXTURE_2D, d, GL_CLAMP_TO_EDGE);
        cairo_destroy(c); cairo_surface_destroy(s); stale = false; } };
}
struct Device {
    bool software;
    int shadowSize, samples;
    mat4 shadowLight{1};
    std::vector<mat4> shadowNodes;
    Context context; GLuint program, behind = 0, behindTex = 0, depth = 0, depthTex = 0, multi = 0, multiColor = 0, multiDepth = 0, plain = 0, plainTex = 0; int W = 0, H = 0;
    std::vector<Vertex> all; std::vector<Solid> solids; std::vector<Material> materials; std::vector<Words> words; Batch opaque, clear, table; bool sorted = false; struct Part { int first, count, node; V mid; bool plastic; }; std::vector<Part> parts; std::array<V, MOST> low{}, high{}; std::array<cairo_surface_t *, 16> kept{};
    std::vector<mat4> nodes{mat4(1)}; mat4 vp{1}; std::vector<unsigned char> pixels; std::string name; int shownW = 1, shownH = 1; bool bare = false; std::array<vec2, LIGHTS> lights{}; 
    int loc(const char *n) { return glGetUniformLocation(program, n); }
    Device(const char *folder) : program(compile(folder)) { lights[63].x = 1;
        name = (const char *)glGetString(GL_RENDERER);
        software = name.starts_with("llvmpipe") || name.starts_with("softpipe") || name.starts_with("Software Rasterizer");
        shadowSize = software ? 768 : 2048;
        samples = software ? 0 : 8;
        glGenFramebuffers(1, &depth); glGenTextures(1, &depthTex); glBindTexture(GL_TEXTURE_2D, depthTex); glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, shadowSize, shadowSize, 0, GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, nullptr);
        for (auto f : {GL_TEXTURE_MIN_FILTER, GL_TEXTURE_MAG_FILTER}) glTexParameteri(GL_TEXTURE_2D, f, GL_LINEAR); for (auto d : {GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T}) glTexParameteri(GL_TEXTURE_2D, d, GL_CLAMP_TO_EDGE); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE);
        glBindFramebuffer(GL_FRAMEBUFFER, depth); glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, depthTex, 0); glDrawBuffer(GL_NONE); glReadBuffer(GL_NONE);
        std::vector<Vertex> t; for (auto q : {vec2(-1, -1), vec2(1, -1), vec2(1, 1), vec2(-1, -1), vec2(1, 1), vec2(-1, 1)}) t.push_back({V(q.x*4000, 0, q.y*4000), V(0, 1, 0), q, 0, 0, -1}); table.load(t);
    }
    // Clear solids keep a range of their own, because they are drawn from the farthest to the nearest.
    void sort() { shadowNodes.clear(); std::vector<Vertex> a, b; parts.clear(); int last = -1; low.fill(V(1e9f)); high.fill(V(-1e9f));
        for (auto &v : all) { { int n = int(v.node); low[n] = min(low[n], v.p); high[n] = max(high[n], v.p); } auto &m = materials[int(v.material)]; if (m.alpha >= 1) { a.push_back(v); continue; } if (int(v.solid) != last) { last = int(v.solid); parts.push_back({int(b.size()), 0, int(v.node), V(0), m.finish == 8}); } auto &p = parts.back(); p.mid = (p.mid*float(p.count)+v.p)/float(p.count+1); p.count++; b.push_back(v); }
        opaque.load(a); clear.load(b); sorted = true; }
    void look() { glBindFramebuffer(GL_READ_FRAMEBUFFER, multi); glBindFramebuffer(GL_DRAW_FRAMEBUFFER, behind); glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST); glActiveTexture(GL_TEXTURE2); glBindTexture(GL_TEXTURE_2D, behindTex); glGenerateMipmap(GL_TEXTURE_2D); glActiveTexture(GL_TEXTURE0); glBindFramebuffer(GL_FRAMEBUFFER, multi); }
    void size(int w, int h) {
        if (w == W && h == H) return; W = w; H = h; if (!multi) { glGenFramebuffers(1, &multi); glGenRenderbuffers(1, &multiColor); glGenRenderbuffers(1, &multiDepth); glGenFramebuffers(1, &plain); glGenTextures(1, &plainTex); glGenFramebuffers(1, &behind); glGenTextures(1, &behindTex); }
        glBindFramebuffer(GL_FRAMEBUFFER, multi); glBindRenderbuffer(GL_RENDERBUFFER, multiColor); glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_RGBA8, w, h); glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, multiColor);
        glBindRenderbuffer(GL_RENDERBUFFER, multiDepth); glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT24, w, h); glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, multiDepth); if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) throw std::runtime_error("The picture can't be this large");
        glBindFramebuffer(GL_FRAMEBUFFER, plain); glBindTexture(GL_TEXTURE_2D, plainTex); glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr); glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, plainTex, 0);
        glBindFramebuffer(GL_FRAMEBUFFER, behind); glBindTexture(GL_TEXTURE_2D, behindTex); glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR); for (auto d : {GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T}) glTexParameteri(GL_TEXTURE_2D, d, GL_CLAMP_TO_EDGE); glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, behindTex, 0); }
    void render(const Pose *p, int n, const Eye &e, const Studio &s, int w, int h) {
        nodes.assign(std::max(n, 1), mat4(1)); for (int i = 0; i < n; i++) { V o(p[i].px, p[i].py, p[i].pz), a(p[i].ax, p[i].ay, p[i].az); mat4 m = translate(mat4(1), V(p[i].mx, p[i].my, p[i].mz)+o); if (dot(a, a) > 0) m = rotate(m, radians(p[i].angle), normalize(a)); V g(p[i].gx ? p[i].gx : 1, p[i].gy ? p[i].gy : 1, p[i].gz ? p[i].gz : 1); m = translate(scale(m, g), -o); nodes[i] = p[i].parent >= 0 && p[i].parent < i ? nodes[p[i].parent]*m : m; }
        if (!sorted) sort(); for (auto &q : words) if (q.stale) q.paint(); size(w, h);
        V target(e.tx, e.ty, e.tz), key = normalize(V(s.key[0], s.key[1], s.key[2])); mat4 turn = rotate(mat4(1), radians(e.yaw), V(0, 1, 0))*rotate(mat4(1), radians(-e.pitch), V(1, 0, 0)); V back = V(turn*vec4(0, 0, 1, 0)), up = V(turn*rotate(mat4(1), radians(e.roll), V(0, 0, 1))*vec4(0, 1, 0, 0)), eye = target+back*e.distance;
        float half = e.distance*tan(radians(e.fov/2)), aspect = float(w)/h, close = std::max(1.f, e.distance-900), reach = e.distance+9000; auto P = e.flat ? ortho(-half*aspect, half*aspect, -half, half, -3000.f, reach) : perspective(radians(e.fov), aspect, close, reach);
        vp = translate(mat4(1), V(e.sx, e.sy, 0))*P*lookAt(eye, target, up); // What stands on the table: the first node, or, if that is empty, each of its children: sections that can be taken apart.
        std::vector<vec4> feet; std::vector<float> lifts; V all0(1e9f), all1(-1e9f); for (int i = 0; i < n && feet.size() < 8; i++) { if (low[i].x > high[i].x || (i && (low[0].x <= high[0].x || p[i].parent != 0))) continue; V a(1e9f), b(-1e9f); for (int k = 0; k < 8; k++) { V q = V(nodes[i]*vec4(k&1 ? high[i].x : low[i].x, k&2 ? high[i].y : low[i].y, k&4 ? high[i].z : low[i].z, 1)); a = min(a, q); b = max(b, q); }
            feet.push_back({(a.x+b.x)/2, (a.z+b.z)/2, std::max(1.f, (b.x-a.x)/2-6), std::max(1.f, (b.z-a.z)/2-5.4f)}); lifts.push_back(std::max(a.y, 0.f)); all0 = min(all0, a); all1 = max(all1, b); }
        float wide = all1.x-all0.x, span = 260; V mid(0, 60, -97); if (all1.y > 200 || wide > 330) { mid = V((all0.x+all1.x)/2, all1.y/2, -97); span = std::max(span, length(all1-V(all0.x, 0, all0.z))/2+20); } // large ones: keep all of it in the light
        auto light = ortho(-span, span, -span, span, 1.f, 1400.f)*lookAt(mid+key*700.f, mid, abs(key.y) > .98f ? V(0, 0, -1) : V(0, 1, 0));
        glUseProgram(program); auto U3 = [&](const char *k, V v) { glUniform3fv(loc(k), 1, value_ptr(v)); }; auto M4 = [&](const char *k, const mat4 &m) { glUniformMatrix4fv(loc(k), 1, GL_FALSE, value_ptr(m)); };
        std::vector<float> a, b, c; for (auto &m : materials) { a.insert(a.end(), {m.r, m.g, m.b, m.rough}); b.insert(b.end(), {m.metal, m.grain, m.size, float(m.finish)}); c.insert(c.end(), {m.glow, m.alpha, 0, 0}); } int k = int(materials.size()); glUniform4fv(loc("paint"), k, a.data()); glUniform4fv(loc("finish"), k, b.data()); glUniform4fv(loc("extra"), k, c.data());
        glUniformMatrix4fv(loc("nodes"), int(nodes.size()), GL_FALSE, value_ptr(nodes[0])); glUniform2fv(loc("lights"), LIGHTS, value_ptr(lights[0])); U3("eye", eye); U3("view", back); U3("key", key); U3("ground", V(s.ground[0], s.ground[1], s.ground[2])); glUniform1f(loc("fill"), s.fill); glUniform1f(loc("shade"), s.shadow); glUniform1f(loc("halfWide"), 700); glUniform1f(loc("reach"), (s.reach > 0 ? s.reach : 258)+(feet.size() > 1 ? std::max(0.f, wide-160)/2 : 0)); glUniform2f(loc("spot"), feet.size() > 1 ? (all0.x+all1.x)/2 : 0, -97); glUniform1f(loc("soft"), .024f*260/span); glUniform1i(loc("bare"), s.bare); bare = s.bare; glUniform1i(loc("flatView"), e.flat); M4("light", light);
        glUniform1i(loc("shadowSamples"), software ? 6 : 40); glUniform1i(loc("shadowMap"), 0); glUniform1i(loc("ink"), 1); glUniform1i(loc("behind"), 2); glUniform2f(loc("screen"), W, H); { mat3 t = transpose(mat3(turn)); glUniformMatrix3fv(loc("toEye"), 1, GL_FALSE, value_ptr(t)); } glUniform1i(loc("standing"), int(feet.size())); if (!feet.empty()) { glUniform4fv(loc("foot"), int(feet.size()), value_ptr(feet[0])); glUniform1fv(loc("lift"), int(lifts.size()), lifts.data()); } glEnable(GL_DEPTH_TEST); glDisable(GL_BLEND); glDepthMask(GL_TRUE);
        // Camera movement and changing displays leave the light-space depth map intact.
        if (shadowNodes != nodes || shadowLight != light) {
            glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D, 0); glBindFramebuffer(GL_FRAMEBUFFER, depth); glViewport(0, 0, shadowSize, shadowSize); glClear(GL_DEPTH_BUFFER_BIT); M4("vp", light); glUniform1i(loc("mode"), 5); glEnable(GL_POLYGON_OFFSET_FILL); glPolygonOffset(1.5, 2); opaque.draw(); glUniform1i(loc("mode"), 3); clear.draw(); glDisable(GL_POLYGON_OFFSET_FILL);
            shadowNodes = nodes; shadowLight = light;
        }
        glBindTexture(GL_TEXTURE_2D, depthTex); glBindFramebuffer(GL_FRAMEBUFFER, multi); glViewport(0, 0, W, H); auto bg = [](float v) { return std::pow(v*.9f, 1/2.2f); }; if (s.bare) glClearColor(0, 0, 0, 0); else glClearColor(bg(s.ground[0]), bg(s.ground[1]), bg(s.ground[2]), 1); glClear(GL_COLOR_BUFFER_BIT|GL_DEPTH_BUFFER_BIT); glEnable(GL_MULTISAMPLE); M4("vp", vp);
        glUniform1i(loc("mode"), 1); if (!e.flat || e.pitch > 1) table.draw(); glUniform1i(loc("mode"), 0); opaque.draw();
        glEnable(GL_BLEND); glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA); glDepthMask(GL_FALSE); glUniform1i(loc("mode"), 2); glActiveTexture(GL_TEXTURE1);
        for (auto &q : words) { if (q.text.empty()) continue; glBindTexture(GL_TEXTURE_2D, q.tex); glUniform4f(loc("inkColor"), q.l.r, q.l.g, q.l.b, q.l.glow); q.at.draw(); }
        glActiveTexture(GL_TEXTURE0); glUniform1i(loc("mode"), 4); glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC1_ALPHA); glEnable(GL_CULL_FACE); auto far = [&](const Part &q) { return dot(V(nodes[std::min(size_t(q.node), nodes.size()-1)]*vec4(q.mid, 1))-target, back); };
        std::sort(parts.begin(), parts.end(), [&](auto &p, auto &q) { return far(p) < far(q); }); bool half2 = false; if (clear.count) look(); // plastic sees what is behind it: first the solid parts, halfway also the far shell
        for (auto &q : parts) { if (!half2 && q.plastic && far(q) > 0) { half2 = true; look(); } glBindVertexArray(clear.vao); for (auto side : {GL_FRONT, GL_BACK}) { glCullFace(side); glDrawArrays(GL_TRIANGLES, q.first, q.count); } } glDisable(GL_CULL_FACE); glDepthMask(GL_TRUE);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, multi); glBindFramebuffer(GL_DRAW_FRAMEBUFFER, plain); glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST); glBindFramebuffer(GL_FRAMEBUFFER, plain); pixels.resize(size_t(W)*H*4); glReadPixels(0, 0, W, H, GL_BGRA, GL_UNSIGNED_BYTE, pixels.data()); if (auto g = glGetError()) throw std::runtime_error("OpenGL error "+std::to_string(g));
    }
};
template <class F> static int guarded(Device *d, F f) { if (!d) return 0; try { eglMakeCurrent(d->context.d, 0, 0, d->context.c); return f(); } catch (std::exception &e) { failure = e.what(); return 0; } }
Device *deviceCreate(const char *folder) { try { return new Device(folder); } catch (std::exception &e) { failure = e.what(); return nullptr; } }
const char *deviceError(void) { return failure.c_str(); }
const char *deviceName(Device *d) { return d->name.c_str(); }
int deviceSoftware(Device *d) { return d->software; }
int deviceModel(Device *d, const Solid *s, int n, const Material *m, int k, const Label *l, int t, const float *o, int oc) {
    return guarded(d, [&] { if (n < 1 || n > 4096 || k < 1 || k > MOST || t < 0 || t > 512) throw std::runtime_error("A device needs 1 to 4096 solids and 1 to 64 materials");
        Mesh mesh; mesh.software = d->software; for (int i = 0; i < n; i++) { auto &q = s[i]; if (!(q.w > 0 && q.h > 0 && q.d > 0 && std::isfinite(q.x+q.y+q.z+q.w+q.h+q.d+q.r+q.bevel+q.a+q.b+q.c+q.e+q.f)) || q.node < 0 || q.node >= MOST || q.material < 0 || q.material >= k || q.kind < 0 || q.kind > 4 || q.axis < 0 || q.axis > 4) throw std::runtime_error("Solid "+std::to_string(i)+" has a value that can't be used"); if (q.kind == 4) { int at = int(q.a); auto need = [&](int k) { if (at < 0 || at+k > oc) throw std::runtime_error("Solid "+std::to_string(i)+" has an outline that ends too early"); }; need(1); int loops = int(o[at++]); if (loops < 1 || loops > 64) throw std::runtime_error("Solid "+std::to_string(i)+" has no outline"); for (int j = 0; j < loops; j++) { need(1); int c = int(o[at++]); if (c < 3 || c > 512) throw std::runtime_error("Solid "+std::to_string(i)+" has an outline without corners"); need(3*c); at += 3*c; } } mesh.add(q, i, o); }
        for (auto &w : d->words) { glDeleteTextures(1, &w.tex); glDeleteBuffers(1, &w.at.buffer); glDeleteVertexArrays(1, &w.at.vao); } d->words.clear();
        for (int i = 0; i < t; i++) { Words w; w.l = l[i]; w.text = l[i].text ? l[i].text : ""; w.l.text = nullptr; if (!(w.l.w > 0 && w.l.h > 0) || w.l.node < 0 || w.l.node >= MOST) throw std::runtime_error("Label "+std::to_string(i)+" has no size"); Mesh q; q.s = Solid{}; q.s.node = w.l.node; q.s.axis = w.l.axis; q.s.x = w.l.x; q.s.y = w.l.y; q.s.z = w.l.z;
            for (auto c : {vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 0), vec2(1, 1), vec2(0, 1)}) q.put(V((c.x-.5f)*w.l.w, (c.y-.5f)*w.l.h, .06f), V(0, 0, 1), vec2(c.x, 1-c.y)); w.at.load(q.v); d->words.push_back(std::move(w)); }
        d->all = std::move(mesh.v); d->solids.assign(s, s+n); d->materials.assign(m, m+k); d->sorted = false; return 1; }); }
void deviceMaterials(Device *d, const Material *m, int k) { if (d && k == int(d->materials.size())) { d->materials.assign(m, m+k); d->sorted = false; } }
void deviceLights(Device *d, const float *p, int n) { if (!d) return; d->lights.fill(vec2(0)); d->lights[63].x = 1; for (int i = 0; i < std::min(n, LIGHTS); i++) d->lights[i] = {p[2*i], p[2*i+1]}; }
int deviceText(Device *d, int i, const char *t) { if (!d || i < 0 || i >= int(d->words.size()) || !t) return 0; auto &w = d->words[i]; if (w.text != t) { w.text = t; w.stale = true; } return 1; }
int deviceDraw(Device *d, const Pose *p, int n, Eye e, Studio s, pk_context *ctx, int x, int y, int w, int h, float density) {
    return guarded(d, [&] { if (w < 2 || h < 2 || w > 8192 || h > 8192 || n > MOST || d->all.empty()) return 0; density = std::clamp(density, .25f, 3.f); d->shownW = w; d->shownH = h; d->render(p, n, e, s, std::min(int(w*density), 8192), std::min(int(h*density), 8192));
        if (auto cr = reinterpret_cast<cairo_t *>(ctx)) { auto i = cairo_image_surface_create_for_data(d->pixels.data(), d->bare ? CAIRO_FORMAT_ARGB32 : CAIRO_FORMAT_RGB24, d->W, d->H, d->W*4); cairo_save(cr); cairo_translate(cr, x, y+h); cairo_scale(cr, double(w)/d->W, -double(h)/d->H); cairo_set_source_surface(cr, i, 0, 0); cairo_rectangle(cr, 0, 0, d->W, d->H); cairo_fill(cr); cairo_restore(cr); cairo_surface_destroy(i); } return 1; }); }
int devicePick(Device *d, float x, float y, float hit[3]) {
    if (!d || d->all.empty()) return -1; auto inv = inverse(d->vp); vec2 q(2*x/d->shownW-1, 1-2*y/d->shownH); auto un = [&](float z) { vec4 p = inv*vec4(q, z, 1); return V(p)/p.w; }; V o = un(-1), dir = un(1)-o; float best = 1e9f, glass = 1e9f; int who = -1, through = -1; // clear plastic is only hit when nothing is behind it
    for (size_t i = 0; i+2 < d->all.size(); i += 3) { auto &v = d->all[i]; int n = int(v.node); if (n >= int(d->nodes.size())) continue; auto &m = d->nodes[n]; V a = V(m*vec4(v.p, 1)), e1 = V(m*vec4(d->all[i+1].p, 1))-a, e2 = V(m*vec4(d->all[i+2].p, 1))-a, h = cross(dir, e2); float det = dot(e1, h); if (std::fabs(det) < 1e-9f) continue; V s = o-a; float u = dot(s, h)/det; if (u < 0 || u > 1) continue; V c = cross(s, e1); float w = dot(dir, c)/det; if (w < 0 || u+w > 1) continue; float t = dot(e2, c)/det; if (t <= 0) continue; if (d->materials[int(v.material)].finish == 8) { if (t < glass) { glass = t; through = int(v.solid); } continue; } if (t < best) { best = t; who = int(v.solid); if (hit) { V p = V(inverse(m)*vec4(o+dir*t, 1)); hit[0] = p.x; hit[1] = p.y; hit[2] = p.z; } } }
    return who < 0 ? through : who; }
int devicePixels(Device *d, unsigned char *out, int capacity, int *height) { if (!d || d->pixels.empty()) return 0; if (height) *height = d->H; if (out && capacity >= int(d->pixels.size())) for (int y = 0; y < d->H; y++) for (int x = 0; x < d->W; x++) { auto *p = &d->pixels[4*(size_t(d->H-1-y)*d->W+x)]; auto *q = out+4*(size_t(y)*d->W+x); q[0] = p[2]; q[1] = p[1]; q[2] = p[0]; q[3] = p[3]; } return d->W; }
void deviceSize(Device *d, int *w, int *h) { *w = d->shownW; *h = d->shownH; }
int deviceBounds(Device *d, float box[4]) { if (!d || d->all.empty()) return 0; vec2 lo(1e9f), hi(-1e9f); for (auto &v : d->all) { if (int(v.node) >= int(d->nodes.size())) continue; vec4 p = d->vp*d->nodes[int(v.node)]*vec4(v.p, 1); if (p.w <= 0) continue; vec2 q((p.x/p.w+1)*.5f*d->shownW, (1-p.y/p.w)*.5f*d->shownH); lo = min(lo, q); hi = max(hi, q); } if (hi.x < lo.x) return 0; box[0] = lo.x; box[1] = lo.y; box[2] = hi.x-lo.x; box[3] = hi.y-lo.y; return 1; }
int deviceSolid(Device *d, int x, int y) { if (d->pixels.empty() || x < 0 || y < 0 || x >= d->shownW || y >= d->shownH) return 0; auto *p = &d->pixels[4*(size_t(d->H-1-y*d->H/d->shownH)*d->W+x*d->W/d->shownW)]; return p[3] > 170 || std::max({p[0], p[1], p[2]}) > 1; } // the shadow is black; clear plastic always adds some light
void deviceKeep(Device *d, int i) { if (!d || i < 0 || i >= int(d->kept.size()) || d->pixels.empty()) return; if (d->kept[i]) cairo_surface_destroy(d->kept[i]); auto s = d->kept[i] = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, d->W, d->H); auto to = cairo_image_surface_get_data(s); for (int y = 0; y < d->H; y++) memcpy(to+size_t(y)*cairo_image_surface_get_stride(s), &d->pixels[size_t(d->H-1-y)*d->W*4], size_t(d->W)*4); cairo_surface_mark_dirty(s); }
void deviceShow(Device *d, int i, pk_context *ctx, float x, float y, float w, float h) { auto c = reinterpret_cast<cairo_t *>(ctx); if (!d || !c || i < 0 || i >= int(d->kept.size()) || !d->kept[i]) return; auto s = d->kept[i]; cairo_save(c); cairo_translate(c, x, y); cairo_scale(c, double(w)/cairo_image_surface_get_width(s), double(h)/cairo_image_surface_get_height(s)); cairo_set_source_surface(c, s, 0, 0); cairo_paint(c); cairo_restore(c); }
void deviceFree(Device *d) { if (d) for (auto s : d->kept) if (s) cairo_surface_destroy(s); delete d; }
