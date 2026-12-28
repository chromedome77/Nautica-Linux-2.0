#include <cairo/cairo.h>
#include <cmath>
#include <ctime>
#include <sys/mman.h>

struct Rect {
    int x,y,w,h;
    bool has(int u,int v)const{return x<=u && u<x+w && y<=v && v<y+h;}
};
constexpr int ink=0x263132,paper=0xfffae9,cream=0xf6f0de,sky=0xb5e1df,blue=0x1565b9,
              mint=0x94d4bd,peach=0xf29a76,gold=0xffcf73;
struct Drawing {
    cairo_surface_t *surface;
    cairo_t *c;
    explicit Drawing(void *buf) {
        surface=cairo_image_surface_create_for_data((unsigned char*)buf,CAIRO_FORMAT_RGB24,deskWidth,deskHeight,deskWidth*4);
        c=cairo_create(surface);
        cairo_set_line_join(c,CAIRO_LINE_JOIN_ROUND);cairo_set_line_cap(c,CAIRO_LINE_CAP_ROUND);
    }
    ~Drawing(){cairo_destroy(c);cairo_surface_destroy(surface);}
    void color(int v,double a=1){cairo_set_source_rgba(c,(v>>16)/255.,((v>>8)&255)/255.,(v&255)/255.,a);}
    void finish(int fill,int edge,double weight) {
        if(fill>=0){color(fill);cairo_fill_preserve(c);}
        if(edge>=0){color(edge);cairo_set_line_width(c,weight);cairo_stroke(c);}
        cairo_new_path(c);
    }
    void box(Rect r,int fill,int edge=ink,double radius=6,double weight=2) {
        int x=r.x,y=r.y,w=r.w,h=r.h;
        if(!radius)cairo_rectangle(c,x,y,w,h);
        else for(int i=0;i<4;i++)
            cairo_arc(c,i==0||i==3?x+w-radius:x+radius,i<2?y+h-radius:y+radius,radius,i*M_PI/2,(i+1)*M_PI/2);
        cairo_close_path(c);finish(fill,edge,weight);
    }
    void dot(double x,double y,double radius,int fill,int edge=ink,double weight=2) {
        cairo_arc(c,x,y,radius,0,2*M_PI);finish(fill,edge,weight);
    }
    void line(double x,double y,double xx,double yy,int col=ink,double weight=2) {
        cairo_move_to(c,x,y);cairo_line_to(c,xx,yy);finish(-1,col,weight);
    }
    void shape(initializer_list<int> pts,int fill,int edge=ink,double weight=2) {
        for(auto i=pts.begin();i!=pts.end();i+=2)cairo_line_to(c,*i,i[1]);
        cairo_close_path(c);finish(fill,edge,weight);
    }
    void text(int x,int y,string s,int size=16,bool bold=false,int col=ink,bool center=false,int limit=0) {
        cairo_select_font_face(c,"Inter",CAIRO_FONT_SLANT_NORMAL,bold?CAIRO_FONT_WEIGHT_BOLD:CAIRO_FONT_WEIGHT_NORMAL);
        cairo_set_font_size(c,size);
        cairo_text_extents_t ext{};
        auto length=[&](const string &v){cairo_text_extents(c,v.c_str(),&ext);return ext.x_advance;};
        if(limit>0 && length(s)>limit){
            // The bounded entries and paths are ASCII. Truncate before adding the ellipsis.
            size_t lo=0,hi=s.size();
            while(lo<hi){
                size_t mid=(lo+hi+1)/2;
                if(length(s.substr(0,mid)+"...")<=limit)lo=mid;else hi=mid-1;
            }
            s.resize(lo);while(!s.empty() && (s.back()&128))s.pop_back();s+="...";
        }
        color(col);cairo_move_to(c,center?round(x-length(s)/2):x,y);cairo_show_text(c,s.c_str());cairo_new_path(c);
    }
    void icon(int id,int x,int y,double size) {
        cairo_save(c);cairo_translate(c,x-size/2,y-size/2);cairo_scale(c,size/56,size/56);
        switch(id) {
        case 0:case 1:
            box({10,3,37,40},ink,ink,4,2.5);box({7,3,36,40},paper,ink,4,2.4);
            box({12,8,26,21},sky,ink,3);line(20,14,20,17);line(29,14,29,17);
            line(22,22,25,23);line(25,23,29,21);line(30,35,39,35,ink,3);
            dot(14,35,2,mint,ink,1);
            shape({7,42,43,42,50,51,3,51},paper,ink,2.5);line(13,47,37,47);break;
        case 2:
            shape({6,44,6,9,23,9,28,14,50,14,50,46},gold,ink,2.4);
            shape({9,38,15,12,39,5,47,34},paper);line(21,17,36,13);
            shape({3,21,52,21,47,48,9,48},sky,ink,2.6);
            line(10,25,46,25,paper,2);box({30,36,11,5},paper,ink,1,1.5);break;
        case 3:case 6:
            dot(28,28,23,id==3?mint:sky,ink,2.6);
            if(id==3){
                for(int y:{17,28,39})line(y==28?6:9,y,y==28?50:47,y);
                cairo_move_to(c,28,5);cairo_curve_to(c,12,12,12,44,28,51);cairo_curve_to(c,44,44,44,12,28,5);
                finish(-1,ink,2);
            } else {
                dot(28,28,18,paper);
                shape({39,14,33,32,17,42,23,24},peach);shape({17,42,23,24,33,32},sky);
                dot(28,28,2,ink,-1);
            }break;
        case 4:
            box({18,5,20,16},paper,ink,4,3);box({5,15,48,34},ink);
            box({3,12,47,34},paper,ink,5,2.6);
            line(4,22,49,22);box({10,19,6,8},gold,ink,1);box({37,19,6,8},gold,ink,1);
            box({21,23,11,19},paper,-1,0);line(26,25,26,38,0xd25a47,5);line(20,31,32,31,0xd25a47,5);break;
        case 5:
            box({6,8,44,35},ink,ink,16);box({3,5,44,35},paper,ink,16,2.5);
            shape({13,36,9,49,25,39},paper);line(14,36,23,38,paper,4);
            for(int i:{15,25,35})dot(i,22,3,i==25?peach:mint);
            break;
        case 7:
            box({7,11,45,36},ink);box({4,8,45,36},paper,ink,5,2.5);box({8,16,37,23},ink,-1,2);
            line(14,22,20,27,mint,3);line(20,27,14,32,mint,3);line(25,33,34,33,paper,3);break;
        case 8:dot(28,28,21,peach,ink,2.5);dot(28,28,11,paper);line(28,12,28,24,peach,7);line(28,12,28,24,ink,3);break;
        case 9:
            cairo_translate(c,28,28);cairo_rotate(c,.58);cairo_translate(c,-28,-28);
            box({17,2,22,21},paper,ink,1,2.5);box({21,8,4,5},ink,-1,0);box({31,8,4,5},ink,-1,0);
            box({16,18,27,34},ink);box({13,16,27,34},mint,ink,5,2.6);
            line(18,20,35,20,paper);dot(26,40,4,paper);break;
        default:
            box({12,7,34,44},ink);shape({9,4,34,4,43,13,43,48,9,48},paper,ink,2.5);
            shape({34,4,34,14,43,14},gold);for(int j:{20,26,32,38})line(16,j,j==38?25:35,j);break;
        }
        cairo_restore(c);
    }
    void coast() {
        auto gradient=cairo_pattern_create_linear(0,0,0,620);
        cairo_pattern_add_color_stop_rgb(gradient,0,.62,.84,.85);
        cairo_pattern_add_color_stop_rgb(gradient,1,.97,.96,.81);
        cairo_set_source(c,gradient);cairo_paint(c);cairo_pattern_destroy(gradient);
        dot(994,203,78,0xffde94,-1);dot(994,203,67,0xffe9b6,-1);
        auto cloud=[&](int x,int y,int s) {
            for(int i=0;i<5;i++)dot(x+s*i,y-s*(i==2),s*(i==2?1.5:i==3?1.18:.8),paper,-1);
            box({x-s,y,6*s,s},paper,-1,s*.45);
        };
        cloud(62,168,29);cloud(305,118,16);cloud(855,92,19);cloud(1053,249,32);
        cloud(718,235,24);cloud(25,295,12);cloud(576,58,14);
        for(int i=0;i<4;i++){
            int x=165+i*30,y=238-19*(i%3);
            line(x-9,y-4,x,y,ink,2.4);line(x,y,x+8,y-6,ink,2.4);
        }
        shape({0,401,158,365,358,382,698,403,910,357,1120,378,1280,324,1280,515,0,515},0x87beba,-1);
        box({0,416,1280,384},0x82c6c4,-1,0);
        for(int y=424;y<800;y+=17)
            for(int j=0;j<9;j++){
                int x=(j*181+y*7)%1320-55;
                line(x,y,x+20+(j*7+y)%70,y,(j+y)%4?0xa8deda:0xfaf0c6,2);
            }
        shape({0,397,97,409,184,389,242,395,285,417,312,439,0,439},0x446b64,-1);
        shape({183,390,191,305,217,305,226,390},paper,ink,2.5);
        shape({187,346,219,346,221,363,186,363},peach,ink,2);
        box({186,283,35,22},gold,ink,2,2.5);line(204,284,204,300);box({179,302,49,7},paper,ink,1);
        shape({180,283,204,265,227,283},peach,ink,2.5);
        line(204,257,204,267);dot(204,256,3,gold);
        box({200,369,8,20},ink,-1,4);box({201,321,6,10},ink,-1,2);
        shape({0,389,93,409,173,385,245,387,291,421,177,410,0,430},0x80a980,-1);
        shape({1042,493,1089,493,1079,504,1052,504},ink,-1);line(1065,445,1065,494);
        shape({1061,451,1040,487,1061,487},paper,-1);shape({1069,459,1069,487,1086,487},peach,-1);
        shape({0,622,195,655,407,653,691,673,980,592,1150,564,1280,567,1280,800,0,800},0xfff3d4,-1);
        shape({0,636,158,671,410,672,680,693,981,611,1152,578,1280,580,1280,800,0,800},0xc3d9aa,-1);
        shape({0,720,260,678,590,725,838,698,1053,707,1280,620,1280,800,0,800},0xa4c7a0,-1);
    }
};
