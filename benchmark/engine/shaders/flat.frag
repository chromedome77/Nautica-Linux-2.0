#version 460
layout(set=0,binding=0) uniform sampler2D stone; layout(location=0) in vec2 uv; layout(location=0) out vec4 colour;      // 32 looks into a texture for each pixel, each smoothed over 16 places
void main() { vec4 s=vec4(0); for(int i=0;i<32;++i){ float a=float(i)*0.19635; mat2 r=mat2(cos(a),-sin(a),sin(a),cos(a)); s+=texture(stone,r*(uv*vec2(9.0,2.0))+float(i)*0.13); } colour=s/32.0; }
