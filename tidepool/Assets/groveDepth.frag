#version 330 core
in vec2 st;
flat in int kind;
uniform sampler2DArray flora;
void main(){
    if(kind==11||kind==12||kind==14){
        if(texture(flora,vec3(st,kind-10)).a<(kind==11?.24:.39))discard;
    }
}
