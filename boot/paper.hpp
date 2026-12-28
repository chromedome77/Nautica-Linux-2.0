// Nautica's small console editor. Never paint file bytes that can control the VT.
#include <clocale>
#include <cwchar>
#include <fcntl.h>
#include <sys/stat.h>
#include <optional>

struct Raw {
    termios saved{};
    Raw() {
        tcgetattr(0,&saved);
        auto t=saved;
        t.c_lflag&=~(ICANON|ECHO|ISIG|IEXTEN);
        t.c_iflag&=~(IXON|ICRNL);
        t.c_cc[VMIN]=1;t.c_cc[VTIME]=0;
        tcsetattr(0,TCSANOW,&t);
    }
    ~Raw(){tcsetattr(0,TCSANOW,&saved);}
};
enum {Up=256,Down,Left,Right,Del,Home,End,PageUp,PageDown};
static int stroke() {
    unsigned char b;
    if(read(0,&b,1)!=1)return -1;
    if(b!=27)return b;
    string seq;
    pollfd p{0,POLLIN,0};
    while(seq.size()<10 && poll(&p,1,60)>0 && read(0,&b,1)==1) {
        seq+=char(b);
        if(seq.size()>1 && (isalpha(b)||b=='~'))break;
    }
    if(seq=="[A" || seq=="OA")return Up;
    if(seq=="[B" || seq=="OB")return Down;
    if(seq=="[C" || seq=="OC")return Right;
    if(seq=="[D" || seq=="OD")return Left;
    if(seq=="[3~")return Del;
    if(seq=="[1~" || seq=="[H" || seq=="OH")return Home;
    if(seq=="[4~" || seq=="[F" || seq=="OF")return End;
    if(seq=="[5~")return PageUp;
    if(seq=="[6~")return PageDown;
    return 27;
}
static constexpr size_t textLimit=2U<<20;
static optional<string> read_text(int dir,const string &name) {
    int fd=openat(dir,name.c_str(),O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0)return {};
    struct stat st{};
    bool ok=!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_size>=0 && size_t(st.st_size)<=textLimit;
    string s(ok?st.st_size:0,0);
    ok=ok && read(fd,s.data(),s.size())==ssize_t(s.size());
    close(fd);
    if(!ok || s.find('\0')!=string::npos)return {};
    return s;
}
static bool store_text(int dir,const string &name,const string &old,const string &text) {
    struct stat st{};
    if(fstatat(dir,name.c_str(),&st,AT_SYMLINK_NOFOLLOW) || !S_ISREG(st.st_mode) || st.st_nlink!=1 ||
       st.st_uid!=geteuid() || !(st.st_mode&S_IWUSR) || read_text(dir,name)!=old)return false;
    string tmp=".nautica-save-"+to_string(getpid());
    int fd=openat(dir,tmp.c_str(),O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC,0600);
    if(fd<0)return false;
    bool ok=write(fd,text.data(),text.size())==ssize_t(text.size()) && !fchmod(fd,st.st_mode&0777) && !fsync(fd);
    if(close(fd) || !ok || renameat(dir,tmp.c_str(),dir,name.c_str())) {
        unlinkat(dir,tmp.c_str(),0);return false;
    }
    return fsync(dir)==0;
}
static int edit_text(int dir,const string &name) {
    auto original=read_text(dir,name);
    if(!original){cout<<"Text files up to 2 MiB only.\n";return 1;}
    string s=*original,clip,note;
    size_t pos=0,top=0;
    bool dirty=false,confirm=false;
    Raw raw;
    auto startOf=[&](size_t p){return p?s.rfind('\n',p-1)+1:0;};
    auto endOf=[&](size_t p){return min(s.size(),s.find('\n',p));};
    auto prev=[&](size_t p){if(p)--p;while(p && (s[p]&0xc0)==0x80)--p;return p;};
    auto next=[&](size_t p){if(p<s.size())++p;while(p<s.size() && (s[p]&0xc0)==0x80)++p;return p;};
    auto cols=[&](size_t a,size_t b,int skip,int width){
        int x=0;
        for(size_t i=a;i<b && x<skip+width;) {
            wchar_t c=0;
            mbstate_t m{};
            size_t n=mbrtowc(&c,&s[i],b-i,&m);
            int len=n>4?-1:wcwidth(c);
            bool tab=s[i]=='\t';
            int step=tab?4-x%4:max(1,len);
            if(x>=skip && x+step<=skip+width)
                cout<<(tab?string(step,' '):len<=0?"?":s.substr(i,n));
            x+=step;i+=n>4?1:max(size_t(1),n);
        }
        return x;
    };
    auto vertical=[&](bool down){
        size_t a=startOf(pos),b=endOf(pos);
        if(down && b==s.size()){pos=b;return;}
        if(!down && !a){pos=0;return;}
        size_t p=down?b+1:startOf(a-1);
        pos=min(endOf(p),p+pos-a);
        while(pos>p && (s[pos]&0xc0)==0x80)--pos;
    };
    for(;;) {
        winsize ws{};ioctl(1,TIOCGWINSZ,&ws);
        int h=max(2,int(ws.ws_row)-4),w=max(16,int(ws.ws_col)-1);
        size_t line=startOf(pos);
        if(top>line)top=line;
        int cy=0;
        for(size_t i=line;i>top;i=startOf(i-1))++cy;
        while(cy>=h){top=endOf(top)+1;cy--;}
        int cx=cols(line,pos,1<<26,0),scroll=max(0,cx-w+2);
        cout<<"\033[?25l\033[H"<<focus<<("  Nautica Nano   /   "+safe(name)+(dirty?"   *":"")).substr(0,w)<<"\033[K"<<reset;
        size_t i=top;
        for(int y=0;y<h;y++){
            cout<<"\033["<<y+2<<";1H\033[2K";
            if(i<=s.size()){size_t j=endOf(i);cols(i,j,y==cy?scroll:0,w);i=j+1;}
        }
        cout<<"\033["<<h+2<<";1H\033[J"<<cyan
            <<(confirm?"Unsaved changes. S save and exit   D discard   Esc cancel":note).substr(0,w)<<reset
            <<"\r\n"<<focus<<"  ^S Save   ^X Exit   ^K Cut line   ^U Paste   ^A Home   ^E End  "<<reset
            <<"\033["<<cy+2<<";"<<cx-scroll+1<<"H\033[?25h"<<flush;
        int k=stroke();
        if(k<0)return 1;
        note.clear();
        if(confirm){
            confirm=false;
            if(k=='d'||k=='D')break;
            if(k=='s'||k=='S'||k==19)confirm=true;
            else continue;
        }
        if(k==24){if(!dirty)break;confirm=true;continue;}
        if(k==19 || k==15 || confirm) {
            string onDisk=s;
            if(dirty && !s.empty() && s.back()!='\n' && (original->empty() || original->back()=='\n') && s.size()<textLimit)
                onDisk+='\n';
            if(!dirty || store_text(dir,name,*original,onDisk)){
                if(dirty)*original=onDisk;
                dirty=false;note="Saved "+to_string(original->size())+" bytes";
                if(confirm)break;
            } else note="Save stopped. Check permissions, space or changes in another window.";
            confirm=false;
        } else if(k==Left)pos=prev(pos);
        else if(k==Right)pos=next(pos);
        else if(k==Up || k==Down)vertical(k==Down);
        else if(k==PageUp || k==PageDown)for(int n=0;n<h;n++)vertical(k==PageDown);
        else if(k==1||k==Home)pos=startOf(pos);
        else if(k==5||k==End)pos=endOf(pos);
        else if(k==11) {
            auto a=startOf(pos),b=min(s.size(),endOf(pos)+1);
            clip=s.substr(a,b-a);s.erase(a,b-a);pos=a;dirty=true;
        } else if(k==8 || k==127 || k==Del) {
            auto a=k==Del?pos:prev(pos),b=k==Del?next(pos):pos;
            if(a<b){s.erase(a,b-a);pos=a;dirty=true;}
        } else {
            string add;
            if(k==21)add=clip;
            else if(k==13 || k==10)add="\n";
            else if(k==9 || (k>=32 && k<256))add=char(k);
            if(!add.empty() && s.size()+add.size()<=textLimit){s.insert(pos,add);pos+=add.size();dirty=true;}
        }
        if(top>pos)top=startOf(pos);
    }
    clear_screen();return 0;
}
