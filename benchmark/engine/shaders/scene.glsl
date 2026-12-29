// A hall with two rows of columns, balls and boxes, a polished floor, a sun with shadows and many small lamps. All shapes are made by formulas.
#version 460
#extension GL_EXT_buffer_reference : require
#extension GL_EXT_scalar_block_layout : require
struct Point { vec3 at; vec3 up; };
struct Thing { vec3 at; float turn; vec3 size; int kind; vec3 colour; float shine; };
layout(buffer_reference,scalar) buffer Points { Point v[]; };
layout(buffer_reference,scalar) buffer Things { Thing v[]; };
layout(buffer_reference,scalar) buffer World { mat4 eye; mat4 mirrored; mat4 sun; vec3 place; float time; vec3 light; int lamps; vec4 lamp[128]; vec4 glow[128]; };
layout(push_constant,scalar) uniform C { World world; Points points; Things things; int pass; int flags; vec2 screen; };      // pass 0 picture, 1 mirror, 2 shadow. flags: 1 shadows, 2 mirror, 4 lamps
layout(set=0,binding=0) uniform sampler2D stone;
layout(set=0,binding=1) uniform sampler2D dark;
layout(set=0,binding=2) uniform sampler2D mirror;
