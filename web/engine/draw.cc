// Chromium's pictures, from its graphics memory straight onto a part of the window. Nothing goes through main memory.
#include "draw.h"
#include <gdk/gdkwayland.h>
#include <cmath>
#include <memory>

static wl_display *display;
static wl_event_queue *queue;
static wl_compositor *compositor;
static wl_subcompositor *subcompositor;
static EGLDisplay egl = EGL_NO_DISPLAY;
static EGLContext context;
static EGLConfig config;
static GLuint program, copy_program, preview, knob, vao, small_frame, small_texture;
static GLint samples, step_size;
static int small_width, small_height;
static bool buffer_age;
static PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC swap_damage;
static GLint u_size, u_radius, u_crop, k_color, k_size;
static PFNEGLCREATEIMAGEKHRPROC make_image;
static PFNEGLDESTROYIMAGEKHRPROC drop_image;
static PFNGLEGLIMAGETARGETTEXTURE2DOESPROC put_image;

static void global(void *, wl_registry *r, uint32_t name, const char *what, uint32_t) {
	if (!strcmp(what, "wl_subcompositor"))
		subcompositor = (wl_subcompositor *)wl_registry_bind(r, name, &wl_subcompositor_interface, 1);
	if (!strcmp(what, "wl_compositor"))
		compositor = (wl_compositor *)wl_registry_bind(r, name, &wl_compositor_interface, 4);
}
static void global_gone(void *, wl_registry *, uint32_t) {}

bool draw_start() {
	GdkDisplay *d = gdk_display_get_default();
	if (!GDK_IS_WAYLAND_DISPLAY(d))
		return false;
	display = gdk_wayland_display_get_wl_display(d);
	queue = wl_display_create_queue(display);
	auto *own = (wl_display *)wl_proxy_create_wrapper(display);
	wl_proxy_set_queue((wl_proxy *)own, queue);
	wl_registry *r = wl_display_get_registry(own);
	static const wl_registry_listener listener = {global, global_gone};
	wl_registry_add_listener(r, &listener, nullptr);
	wl_display_roundtrip_queue(display, queue);
	wl_proxy_wrapper_destroy(own);
	egl = eglGetPlatformDisplay(EGL_PLATFORM_WAYLAND_KHR, display, nullptr);
	if (!compositor || !subcompositor || !eglInitialize(egl, nullptr, nullptr) || !eglBindAPI(EGL_OPENGL_ES_API))
		return false;
	const EGLint want[] = {EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};
	const EGLint three[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
	EGLint got = 0;
	if (!eglChooseConfig(egl, want, &config, 1, &got) || !got)
		return false;
	context = eglCreateContext(egl, config, EGL_NO_CONTEXT, three);
	make_image = (PFNEGLCREATEIMAGEKHRPROC)eglGetProcAddress("eglCreateImageKHR");
	drop_image = (PFNEGLDESTROYIMAGEKHRPROC)eglGetProcAddress("eglDestroyImageKHR");
	put_image = (PFNGLEGLIMAGETARGETTEXTURE2DOESPROC)eglGetProcAddress("glEGLImageTargetTexture2DOES");
	const char *extensions = eglQueryString(egl, EGL_EXTENSIONS);
	buffer_age = extensions && strstr(extensions, "EGL_EXT_buffer_age");
	if (extensions && strstr(extensions, "EGL_KHR_swap_buffers_with_damage"))
		swap_damage = (PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC)eglGetProcAddress("eglSwapBuffersWithDamageKHR");
	else if (extensions && strstr(extensions, "EGL_EXT_swap_buffers_with_damage"))
		swap_damage = (PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC)eglGetProcAddress("eglSwapBuffersWithDamageEXT");
	return context != EGL_NO_CONTEXT && make_image && drop_image && put_image;
}

static GLuint shader(GLenum kind, const char *text) {
	GLuint s = glCreateShader(kind);
	glShaderSource(s, 1, &text, nullptr);
	glCompileShader(s);
	GLint ok;
	glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok) {
		char log[900];
		glGetShaderInfoLog(s, sizeof log, nullptr, log);
		g_printerr("PacificWeb: %s\n", log);
	}
	return s;
}
static void ready() {
	if (program)
		return;
	// Keep the page top row first in the texture. This is also the order expected by picture().
	GLuint quad = shader(GL_VERTEX_SHADER,
		"#version 300 es\nout vec2 at; void main(){ vec2 p=vec2(gl_VertexID&1,gl_VertexID>>1); at=p; gl_Position=vec4(p*2.-1.,0,1); }");
	copy_program = glCreateProgram();
	glAttachShader(copy_program, quad);
	glAttachShader(copy_program, shader(GL_FRAGMENT_SHADER,
		"#version 300 es\n#extension GL_OES_EGL_image_external_essl3 : require\nprecision highp float;\n"
		"in vec2 at; out vec4 color; uniform highp samplerExternalOES page;\n"
		"void main(){ color=vec4(texture(page,at).rgb,1.); }"));
	glLinkProgram(copy_program);
	// Average the same 1x1, 2x2 or 4x4 grid of bilinear samples as before, entirely on the GPU.
	preview = glCreateProgram();
	glAttachShader(preview, quad);
	glAttachShader(preview, shader(GL_FRAGMENT_SHADER,
		"#version 300 es\nprecision highp float;\n"
		"out vec4 color; uniform highp sampler2D page; uniform int count; uniform vec2 stepSize;\n"
		"void main(){ vec2 first=(floor(gl_FragCoord.xy)*float(count)+.5)*stepSize; vec3 sum=vec3(0);\n"
		"for(int y=0;y<count;y++) for(int x=0;x<count;x++) sum+=texture(page,first+vec2(x,y)*stepSize).rgb;\n"
		"color=vec4(sum/float(count*count),1.); }"));
	glLinkProgram(preview);
	samples = glGetUniformLocation(preview, "count"), step_size = glGetUniformLocation(preview, "stepSize");
	program = glCreateProgram();
	// crop is the part of the picture that is shown: more than 1 when the place has grown and Chromium hasn't drawn it yet
	glAttachShader(program, shader(GL_VERTEX_SHADER,
		"#version 300 es\nuniform vec2 crop; out vec2 at, part;\n"
		"void main(){ vec2 p=vec2(gl_VertexID&1,gl_VertexID>>1); part=p; at=p*crop; gl_Position=vec4(p.x*2.-1.,1.-p.y*2.,0,1); }"));
	glAttachShader(program, shader(GL_FRAGMENT_SHADER,
		"#version 300 es\nprecision highp float;\n"
		"in vec2 at, part; out vec4 color; uniform highp sampler2D page; uniform vec2 size; uniform vec2 radius;\n"
		"void main(){ vec4 c=texture(page,min(at,vec2(1))); c=vec4(c.rgb,1); vec2 p=part*size, q=vec2(min(p.x,size.x-p.x),size.y-p.y); float a=1.;\n"
		"float r=part.x<.5?radius.x:radius.y; if(q.x<r&&q.y<r) a=clamp(r-distance(q,vec2(r))+.5,0.,1.); color=c*a; }"));
	glLinkProgram(program);
	knob = glCreateProgram();
	glAttachShader(knob, quad);
	glAttachShader(knob, shader(GL_FRAGMENT_SHADER,
		"#version 300 es\nprecision highp float; in vec2 at; out vec4 color; uniform vec2 size, shade;\n"
		"void main(){ vec2 p=at*size, h=size*.5; float r=min(h.x,h.y); vec2 q=abs(p-h)-h+r; float d=length(max(q,0.))+min(max(q.x,q.y),0.)-r; float a=clamp(.5-d,0.,1.)*shade.y; color=vec4(vec3(shade.x)*a,a); }"));
	glLinkProgram(knob);
	k_size = glGetUniformLocation(knob, "size"), k_color = glGetUniformLocation(knob, "shade");
	u_size = glGetUniformLocation(program, "size"), u_radius = glGetUniformLocation(program, "radius");
	u_crop = glGetUniformLocation(program, "crop");
	glGenVertexArrays(1, &vao);
	glGenFramebuffers(1, &small_frame);
	glGenTextures(1, &small_texture);
}

void Layer::make(GdkWindow *parent, int scale) {
	surface = wl_compositor_create_surface(compositor);
	sub = wl_subcompositor_get_subsurface(subcompositor, surface, gdk_wayland_window_get_wl_surface(parent));
	wl_subsurface_set_desync(sub);
	wl_surface_set_buffer_scale(surface, scale);
	wl_region *none = wl_compositor_create_region(compositor); // the pointer goes to the window below
	wl_surface_set_input_region(surface, none);
	wl_region_destroy(none);
	native = wl_egl_window_create(surface, 16 * scale, 16 * scale);
	target = eglCreatePlatformWindowSurface(egl, config, native, nullptr);
}
void Layer::place(int x, int y) {
	if (sub)
		wl_subsurface_set_position(sub, x, y);
}

static EGLImageKHR take(const CefAcceleratedPaintInfo &i) {
	EGLint a[40];
	int n = 0;
	auto put = [&](EGLint key, EGLint value) { a[n++] = key, a[n++] = value; };
	put(EGL_WIDTH, i.extra.coded_size.width);
	put(EGL_HEIGHT, i.extra.coded_size.height);
	put(EGL_LINUX_DRM_FOURCC_EXT, i.format == CEF_COLOR_TYPE_RGBA_8888 ? 0x34324241 : 0x34325241); // AB24, AR24
	static const EGLint keys[][5] = {
		{EGL_DMA_BUF_PLANE0_FD_EXT, EGL_DMA_BUF_PLANE0_OFFSET_EXT, EGL_DMA_BUF_PLANE0_PITCH_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT},
		{EGL_DMA_BUF_PLANE1_FD_EXT, EGL_DMA_BUF_PLANE1_OFFSET_EXT, EGL_DMA_BUF_PLANE1_PITCH_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_HI_EXT},
		{EGL_DMA_BUF_PLANE2_FD_EXT, EGL_DMA_BUF_PLANE2_OFFSET_EXT, EGL_DMA_BUF_PLANE2_PITCH_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_HI_EXT}};
	for (int p = 0; p < i.plane_count && p < 3; p++) {
		put(keys[p][0], i.planes[p].fd), put(keys[p][1], (EGLint)i.planes[p].offset), put(keys[p][2], i.planes[p].stride);
		if (i.modifier != 0x00ffffffffffffffull) // unknown
			put(keys[p][3], (EGLint)(i.modifier & 0xffffffff)), put(keys[p][4], (EGLint)(i.modifier >> 32));
	}
	a[n] = EGL_NONE;
	return make_image(egl, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, nullptr, a);
}

bool Layer::use() {
	EGLSurface where = target != EGL_NO_SURFACE ? target : EGL_NO_SURFACE;
	if ((eglGetCurrentContext() != context || eglGetCurrentSurface(EGL_DRAW) != where) && !eglMakeCurrent(egl, where, where, context))
		return false;
	ready();
	return true;
}
static CefRect enclosing(const CefRect &a, const CefRect &b) {
	if (a.IsEmpty()) return b;
	if (b.IsEmpty()) return a;
	int x = MIN(a.x, b.x), y = MIN(a.y, b.y);
	return {x, y, MAX(a.x + a.width, b.x + b.width) - x, MAX(a.y + a.height, b.y + b.height) - y};
}

bool Layer::keep(const CefAcceleratedPaintInfo &i, const CefRenderHandler::RectList &dirty) {
	if (!use())
		return false;
	EGLImageKHR now = take(i);
	if (!now) {
		static bool said;
		if (!said)
			g_printerr("PacificWeb: the page's picture can't be taken over (%x)\n", eglGetError());
		said = true;
		changed = {};
		return false;
	}
	// CEF may reuse its DMA-BUF as soon as OnAcceleratedPaint returns. Only our own
	// texture may be used later for a tab switch, a preview or a scroll bar fade.
	int w = i.extra.coded_size.width, h = i.extra.coded_size.height;
	bool resize = !texture || w != image_width || h != image_height;
	if (!texture)
		glGenTextures(1, &texture), glGenFramebuffers(1, &frame);
	glBindFramebuffer(GL_FRAMEBUFFER, frame);
	if (resize) {
		glBindTexture(GL_TEXTURE_2D, texture);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
		glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
		glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
		if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
			glBindFramebuffer(GL_FRAMEBUFFER, 0);
			drop_image(egl, now);
			forget();
			return false;
		}
		image_width = w, image_height = h;
	}
	CefRect area;
	if (!resize && !changed.IsEmpty())
		for (const auto &rect : dirty)
			area = enclosing(area, rect);
	CefRect full(0, 0, w, h);
	changed = area.IsEmpty() || area.x < 0 || area.y < 0 || area.width > w - area.x || area.height > h - area.y ? full : area;

	GLuint source;
	glGenTextures(1, &source);
	glBindTexture(GL_TEXTURE_EXTERNAL_OES, source);
	put_image(GL_TEXTURE_EXTERNAL_OES, now);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glUseProgram(copy_program);
	glBindVertexArray(vao);
	glDisable(GL_BLEND);
	glViewport(0, 0, w, h);
	if (changed != full) {
		glEnable(GL_SCISSOR_TEST);
		glScissor(changed.x, changed.y, changed.width, changed.height);
	}
	glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	glDisable(GL_SCISSOR_TEST);
	glBindFramebuffer(GL_FRAMEBUFFER, 0);
	glDeleteTextures(1, &source);
	drop_image(egl, now);
	return true;
}

bool Layer::show(int width, int height, const double radius[2], const Bar *bars, int count, bool new_frame) {
	if (target == EGL_NO_SURFACE || !texture || width < 1 || height < 1 || !use())
		return false;
	glBindFramebuffer(GL_FRAMEBUFFER, 0);
	bool resize = width != shown_width || height != shown_height;
	if (resize) {
		wl_egl_window_resize(native, width, height, 0, 0);
		shown_width = width, shown_height = height;
		eglSwapInterval(egl, 0);
	}

	// EGL may return an older back buffer. Repair all intervening damage in it,
	// but report only this frame's changes to the Wayland compositor.
	CefRect full(0, 0, width, height);
	CefRect damage = new_frame && shown && !resize && !had_bars && !count && width == image_width && height == image_height ? changed : full;
	CefRect repair = full;
	EGLint age = 0;
	if (damage != full && buffer_age && eglQuerySurface(egl, target, EGL_BUFFER_AGE_EXT, &age) && age > 0 && age <= 4) {
		repair = damage;
		for (int n = 0; n < age - 1; n++)
			repair = enclosing(repair, history[n]);
	}
	if (repair != full) {
		glEnable(GL_SCISSOR_TEST);
		glScissor(repair.x, height - repair.y - repair.height, repair.width, repair.height);
	}
	glUseProgram(program);
	glBindVertexArray(vao);
	glDisable(GL_BLEND);
	glBindTexture(GL_TEXTURE_2D, texture);
	glViewport(0, 0, width, height);
	glUniform2f(u_size, width, height), glUniform2f(u_radius, (float)radius[0], (float)radius[1]);
	glUniform2f(u_crop, (float)width / image_width, (float)height / image_height);
	glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	glDisable(GL_SCISSOR_TEST);
	for (int n = 0; n < count; n++) {
		const Bar &b = bars[n];
		glUseProgram(knob);
		glEnable(GL_BLEND);
		glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
		glViewport((int)b.x, height - (int)b.y - (int)b.height, (int)b.width, (int)b.height);
		glUniform2f(k_size, (int)b.width, (int)b.height), glUniform2f(k_color, b.grey, b.alpha);
		glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	}
	EGLint rect[] = {damage.x, height - damage.y - damage.height, damage.width, damage.height};
	if (!((swap_damage && damage != full && swap_damage(egl, target, rect, 1)) || eglSwapBuffers(egl, target))) {
		shown = false;
		return false;
	}
	history[2] = history[1], history[1] = history[0], history[0] = damage;
	had_bars = count > 0;
	wl_display_dispatch_queue_pending(display, queue);
	shown = true;
	return true;
}
void Layer::hide() {
	if (!surface || !shown)
		return;
	shown = false;
	wl_surface_attach(surface, nullptr, 0, 0);
	wl_surface_commit(surface);
	wl_display_flush(display);
}
void Layer::drop() {
	eglMakeCurrent(egl, EGL_NO_SURFACE, EGL_NO_SURFACE, context);
	if (target != EGL_NO_SURFACE)
		eglDestroySurface(egl, target);
	if (native)
		wl_egl_window_destroy(native);
	if (sub)
		wl_subsurface_destroy(sub);
	if (surface)
		wl_surface_destroy(surface);
	wl_display_flush(display);
	surface = nullptr, sub = nullptr, native = nullptr, target = EGL_NO_SURFACE, shown = false, shown_width = shown_height = 0;
}
void Layer::forget() {
	if (!texture || !eglMakeCurrent(egl, EGL_NO_SURFACE, EGL_NO_SURFACE, context))
		return;
	glDeleteFramebuffers(1, &frame);
	glDeleteTextures(1, &texture);
	texture = frame = 0, image_width = image_height = 0;
}
std::vector<uint8_t> Layer::read(int width, int height, bool edge) {
	if (!texture || width < 1 || height < 1 || !use())
		return {};
	if (width == image_width && height == image_height && !edge) {
		glBindFramebuffer(GL_FRAMEBUFFER, frame);
	} else {
		glBindFramebuffer(GL_FRAMEBUFFER, small_frame);
		if (small_width != width || small_height != height) {
			glBindTexture(GL_TEXTURE_2D, small_texture);
			glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
			glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, small_texture, 0);
			if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
				glBindFramebuffer(GL_FRAMEBUFFER, 0);
				small_width = 0;
				return {};
			}
			small_width = width, small_height = height;
		}
		int count = edge ? 1 : image_width / width >= 4 ? 4 : image_width / width >= 2 ? 2 : 1;
		glUseProgram(preview);
		glBindVertexArray(vao);
		glDisable(GL_BLEND);
		glBindTexture(GL_TEXTURE_2D, texture);
		glViewport(0, 0, width, height);
		glUniform1i(samples, count);
		glUniform2f(step_size, 1.f / (width * count), 1.f / (edge ? image_height : height * count));
		glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	}
	std::vector<uint8_t> pixels((size_t)width * height * 4);
	glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels.data());
	glBindFramebuffer(GL_FRAMEBUFFER, 0);
	return pixels;
}
