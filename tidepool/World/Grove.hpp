#pragma once
#include "Terrain.hpp"
namespace wild {
struct Ground {
    GLuint vao=0,buffer=0,indices=0;
    std::vector<Tile> tiles;
    Range levels[4]{};
    std::vector<int> owner;
    int next=0,uploads=0;
    // Stream pages only as needed. Each draw batch pins at most 512 patches.
    static constexpr int capacity=512;
    void load(std::vector<Tile> &&data){
        tiles=std::move(data);
        owner.assign(capacity,-1);
        glGenVertexArrays(1,&vao);glBindVertexArray(vao);
        glGenBuffers(1,&buffer);glBindBuffer(GL_ARRAY_BUFFER,buffer);
        glBufferData(GL_ARRAY_BUFFER,sizeof(Vertex)*page*capacity,nullptr,GL_DYNAMIC_DRAW);
        unsigned offset=0;
        for(int i=0;i<5;i++){
            int count=i==4?1:i==3?2:3;
            glEnableVertexAttribArray(i);
            glVertexAttribPointer(i,count,GL_FLOAT,false,sizeof(Vertex),(void*)(uintptr_t)offset);
            offset+=count*4;
        }
        std::vector<unsigned short> idx;
        for(int l=0;l<4;l++){
            auto v=pattern(1<<l);
            levels[l]={unsigned(v.size()),unsigned(idx.size())};
            idx.insert(idx.end(),v.begin(),v.end());
        }
        glGenBuffers(1,&indices);glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,indices);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,idx.size()*2,idx.data(),GL_STATIC_DRAW);
    }
    void draw(mat4 clip,mat4 camera,float pixels){
        glBindVertexArray(vao);glBindBuffer(GL_ARRAY_BUFFER,buffer);
        int offsets[capacity],counts[capacity],used=0;
        const void *starts[capacity];
        bool pinned[capacity]={};
        auto flush=[&]{
            if(used)glMultiDrawElementsBaseVertex(GL_TRIANGLES,counts,GL_UNSIGNED_SHORT,starts,used,offsets);
            used=0;std::fill_n(pinned,capacity,false);
        };
        for(size_t i=0;i<tiles.size();i++){
            auto &t=tiles[i];
            if(!visible(clip,t.center,t.radius))continue;
            float w=(camera*vec4(t.center,1)).w;
            int lod=t.select(pixels/max(.1f,w));
            if(t.slot<0){
                while(pinned[next])next=(next+1)%capacity;
                if(owner[next]>=0)tiles[owner[next]].slot=-1;
                owner[next]=int(i);t.slot=next;next=(next+1)%capacity;t.level=-1;
            }
            if(t.level<0 || t.level>lod){
                std::array<Vertex,page> patch{};
                int step=1<<lod;
                for(int z=0;z<=side;z++)for(int x=0;x<=side;x++){
                    bool rim=!x||!z||x==side||z==side;
                    bool fan=step>1 && x%step==step/2 && z%step==step/2;
                    if(rim||fan||(!(x%step)&&!(z%step)))patch[z*stride+x]=t.sample(z*stride+x);
                }
                // A coarser fan can use a center missing from the fine grid only at the same level.
                glBufferSubData(GL_ARRAY_BUFFER,t.slot*sizeof(patch),sizeof(patch),patch.data());
                t.level=lod;uploads++;
            }
            pinned[t.slot]=true;
            offsets[used]=t.slot*page;counts[used]=levels[lod].count;
            starts[used++]=(const void*)(uintptr_t)(levels[lod].first*2);
            if(used==capacity)flush();
        }
        flush();
    }
};
struct Twig {V p,n;vec2 uv;float kind;};
static_assert(sizeof(Twig)==36 && sizeof(Instance)==32 && sizeof(Command)==20);
struct Grove {
    std::vector<Twig> vertices;
    std::vector<unsigned> indices;
    std::vector<Instance> plants;
    Range ranges[36]{};
    GLuint vao=0,source=0,indirect=0,sections=0,compute=0;
    size_t count=0;
    void quad(Twig a,Twig b,Twig c,Twig d){
        unsigned i=vertices.size();
        vertices.insert(vertices.end(),{a,b,c,d});
        indices.insert(indices.end(),{i,i+1,i+2,i,i+2,i+3});
    }
    // Successive lateral shoots inherit orientation and taper from the parent limb.
    void fork(Random& r,V base,V axis,float len,int order){
        V side=normalize(cross(axis,V(0,1,0))),up=cross(side,axis);
        V end=base+axis*len;
        float width=len*(order?.024f:.46f);
        if(!order){
            V n=normalize(axis+V(0,.52,0));
            quad({base-side*width,n,{.637,.837},1},{base+side*width,n,{.958,.837},1},
                 {end+side*width,n,{.958,.452},1},{end-side*width,n,{.637,.452},1});
            return;
        }
        for(V arm:{side,up}){
            V n=cross(arm,axis),d=width*arm;
            quad({base-d,n,{0,0},0},{base+d,n,{.15,0},0},{end+.34f*d,n,{.12,.5},0},{end-.34f*d,n,{0,.5},0});
        }
        for(int j=0;j<5;j++){
            float s=j==4?0:(j%2?1.f:-1.f)*r(.47,1.25);
            V dir=normalize(axis+side*s+up*r(-.32,.35)+V(0,.15,0));
            fork(r,base+axis*len*(.23f+.185f*j),dir,len*r(.46,.72),order-1);
        }
    }
    void load(const string& dir,std::vector<Instance>&& all,bool software){
        plants=std::move(all);
        std::ifstream f(dir+"/grove.mesh",std::ios::binary);
        f.exceptions(std::ios::badbit|std::ios::failbit);
        char magic[4];f.read(magic,4);
        if(memcmp(magic,"TPG1",4))throw std::runtime_error("Invalid forest data");
        Random r;
        for(int i=0;i<36;i++){
            unsigned n,m;f.read((char*)&n,4);f.read((char*)&m,4);
            if(!n||!m||n>160000||m>450000||m%3)throw std::runtime_error("Invalid LOD sizes");
            unsigned first=indices.size(),base=vertices.size();
            vertices.resize(base+n);indices.resize(first+m);
            f.read((char*)&vertices[base],36*n);f.read((char*)&indices[first],4*m);
            for(unsigned j=first;j<first+m;j++){
                if(indices[j]>=n)throw std::runtime_error("Invalid LOD index");
                indices[j]+=base;
            }
            if(i<6 && i%3!=2){
                Random shape;shape.rng.seed(433+i/3);
                for(int j=0;j<53;j++){
                    float h=.205f+.013f*j,a=j*2.4f+shape(-.4,.4);
                    V dir=normalize(V(cosf(a),shape(-.32,.23)+h*.27f,sinf(a)));
                    fork(r,V(0,h,0),dir,(1-h)*shape(.093,.152),i%3?1:2);
                }
            }
            ranges[i]={unsigned(indices.size()-first),first};
        }
        glGenVertexArrays(1,&vao);glBindVertexArray(vao);
        GLuint vbo,ebo;
        glGenBuffers(1,&vbo);glBindBuffer(GL_ARRAY_BUFFER,vbo);
        glBufferData(GL_ARRAY_BUFFER,vertices.size()*36,vertices.data(),GL_STATIC_DRAW);
        glGenBuffers(1,&ebo);glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,ebo);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,indices.size()*4,indices.data(),GL_STATIC_DRAW);
        vertices={};indices={};
        for(int i=0;i<4;i++){
            glEnableVertexAttribArray(i);
            glVertexAttribPointer(i,i==3?1:i==2?2:3,GL_FLOAT,false,36,(void*)(uintptr_t)(i==3?32:i*12));
        }
        glGenBuffers(1,&source);glBindBuffer(GL_ARRAY_BUFFER,source);
        for(int i=4;i<6;i++){
            glEnableVertexAttribArray(i);glVertexAttribDivisor(i,1);
            glVertexAttribPointer(i,4,GL_FLOAT,false,32,(void*)(uintptr_t)((i-4)*16));
        }
        if(!software&&epoxy_gl_version()>=43&&!getenv("TIDEPOOL_CPU_LOD")){
            std::stringstream file;file<<std::ifstream(dir+"/grove.comp").rdbuf();
            auto str=file.str();auto src=str.c_str();
            GLuint shader=glCreateShader(GL_COMPUTE_SHADER);
            glShaderSource(shader,1,&src,nullptr);glCompileShader(shader);
            compute=glCreateProgram();glAttachShader(compute,shader);glLinkProgram(compute);
            int ok;glGetProgramiv(compute,GL_LINK_STATUS,&ok);
            if(!ok){
                char log[2048]={};glGetShaderInfoLog(shader,2048,nullptr,log);
                fprintf(stderr,"Tidepool · switching to CPU culling %s\n",log);
                glDeleteProgram(compute);compute=0;
            }
            glDeleteShader(shader);
        }
        if(compute){
            glGenBuffers(1,&indirect);glGenBuffers(1,&sections);
            glBindBuffer(GL_SHADER_STORAGE_BUFFER,sections);
            glBufferData(GL_SHADER_STORAGE_BUFFER,sizeof(ranges),ranges,GL_STATIC_DRAW);
        }
    }
    void update(const std::vector<Prop>& props){
        if(baseCount)plants.resize(baseCount);
        count=plants.size();
        for(auto p:props)if(p.type==5)plants.push_back({{p.x,p.y,p.z,4*p.scale},{1,0,1,0}});
        size_t total=plants.size();
        if(compute){
            glBindBuffer(GL_ARRAY_BUFFER,source);glBufferData(GL_ARRAY_BUFFER,total*sizeof(Instance),plants.data(),GL_STATIC_DRAW);
            glBindBuffer(GL_DRAW_INDIRECT_BUFFER,indirect);glBufferData(GL_DRAW_INDIRECT_BUFFER,total*sizeof(Command),nullptr,GL_STREAM_DRAW);
            plants.resize(count);
        }else{
            baseCount=count;
        }
        count=total;
    }
    size_t baseCount=0;
    void draw(mat4 vp,float pixels,GLuint program){
        glBindVertexArray(vao);
        if(compute){
            glUseProgram(compute);
            glUniformMatrix4fv(glGetUniformLocation(compute,"vp"),1,false,value_ptr(vp));
            glUniform1i(glGetUniformLocation(compute,"total"),int(count));
            glUniform1f(glGetUniformLocation(compute,"pixels"),pixels);
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,0,source);
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,1,sections);
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,2,indirect);
            glDispatchCompute((count+63)/64,1,1);
            glMemoryBarrier(GL_COMMAND_BARRIER_BIT);
            glBindBuffer(GL_DRAW_INDIRECT_BUFFER,indirect);
            glUseProgram(program);
            glMultiDrawElementsIndirect(GL_TRIANGLES,GL_UNSIGNED_INT,nullptr,count,0);
            return;
        }
        std::vector<Instance> groups[36];
        for(auto &a:plants){
            int type=int(a.style.w);float size=a.anchor.w;
            V p=V(a.anchor)+V(0,type<2?size*.5f:0,0);
            float px=pixels*size/max(.05f,(vp*vec4(p,1)).w);
            if(px<=2||!visible(vp,p,size*.82f))continue;
            int level=px>(type<2?360:135)?0:px>(type<2?142:47)?1:2;
            groups[type*3+level].push_back(a);
        }
        glBindBuffer(GL_ARRAY_BUFFER,source);
        for(int i=0;i<36;i++)if(!groups[i].empty()){
            auto &g=groups[i];auto range=ranges[i];
            glBufferData(GL_ARRAY_BUFFER,g.size()*32,g.data(),GL_STREAM_DRAW);
            glDrawElementsInstanced(GL_TRIANGLES,range.count,GL_UNSIGNED_INT,(void*)(uintptr_t)(range.first*4),g.size());
        }
    }
};
}
