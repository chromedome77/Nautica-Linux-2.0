#version 330 core
layout(location=0) in vec3 pos; layout(location=1) in vec3 norm; layout(location=2) in vec2 uv; layout(location=3) in vec3 ids;
uniform mat4 vp, nodes[64]; out vec3 world, N, local, own; out vec2 st,sheet; flat out int material;
void main(){ mat4 m=nodes[int(ids.x)]; vec4 w=m*vec4(pos,1); world=w.xyz; N=mat3(m)*norm; local=pos; own=norm; st=uv; sheet=uv; material=int(ids.y); gl_Position=vp*w; }
