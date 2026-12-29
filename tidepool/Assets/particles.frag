#version 330 core
in vec4 color;
out vec4 outColor;
void main(){
    float r=length(gl_PointCoord-.5);
    if(r>.5)discard;
    outColor=vec4(color.rgb,color.a*(1.-smoothstep(.26,.5,r)));
}
