#include <dirent.h>

struct Cabinet {
    struct Item {string name;bool folder;long size;};
    vector<Item> items;
    vector<string> path;
    vector<int> dirs;
    size_t selected=0,revision=0;
    int source=-1;
    bool moving=false;
    string clipboard,notice;
    int dir()const{return dirs.back();}
    string location()const{
        string title=persistent?"Work":"Temporary";
        for(auto &s:path)title+=" / "+s;
        return title;
    }
    Cabinet(){dirs.push_back(open(".",O_RDONLY|O_DIRECTORY|O_CLOEXEC));refresh();}
    ~Cabinet(){for(int fd:dirs)close(fd);if(source>=0)close(source);}
    void refresh(string name="") {
        ++revision;items.clear();
        DIR *d=fdopendir(openat(dir(),".",O_RDONLY|O_DIRECTORY|O_CLOEXEC));
        if(!d){notice="Cannot read folder.";return;}
        while(auto *e=readdir(d)){
            string n=e->d_name;
            if(n=="." || n==".." || safe(n)!=n)continue;
            struct stat st{};
            if(fstatat(dir(),n.c_str(),&st,AT_SYMLINK_NOFOLLOW) || !(S_ISDIR(st.st_mode)||S_ISREG(st.st_mode)))continue;
            items.push_back({n,S_ISDIR(st.st_mode),st.st_size});
            if(items.size()==4096){notice="Showing the first 4096 items.";break;}
        }
        closedir(d);
        sort(items.begin(),items.end(),[](const Item &a,const Item &b){return a.folder==b.folder?a.name<b.name:a.folder;});
        if(selected>=items.size())selected=items.empty()?0:items.size()-1;
        for(size_t i=0;i<items.size();i++)if(items[i].name==name)selected=i;
    }
    static bool copy(int src,const string &from,int dst,const string &to) {
        int in=openat(src,from.c_str(),O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC);
        if(in<0)return false;
        struct stat st{};
        bool ok=!fstat(in,&st) && S_ISREG(st.st_mode);
        int out=ok?openat(dst,to.c_str(),O_CREAT|O_WRONLY|O_EXCL|O_CLOEXEC,0600):-1;
        ok=out>=0;
        char b[65536];
        while(ok){
            auto n=read(in,b,sizeof b);
            if(n<=0){ok=!n && !fsync(out);break;}
            ok=write(out,b,n)==n;
        }
        close(in);
        if(out>=0 && (close(out)||!ok)){unlinkat(dst,to.c_str(),0);return false;}
        return ok;
    }
    void action(int k,string name="") {
        notice.clear();
        bool has=selected<items.size();
        Item item=has?items[selected]:Item{};
        auto n=item.name;
        if(k=='j' || k==Down){if(selected+1<items.size())selected++;return;}
        if(k=='k' || k==Up){if(selected)selected--;return;}
        if(k==Left || k=='b') {
            if(!path.empty()){n=path.back();path.pop_back();close(dir());dirs.pop_back();refresh(n);}
            return;
        }
        if(k=='v')name=clipboard;
        if(k=='c')name=n+".bak";
        if(k=='n'||k=='f'||k=='r') {
            if(!valid(name)){notice="Use letters, digits, spaces, dot, dash or underscore.";return;}
        }
        bool ok=false;
        if(k=='n') {
            int fd=openat(dir(),name.c_str(),O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0600);
            if(fd>=0){close(fd);refresh(name);action(13);return;}
        } else if(k=='f')ok=!mkdirat(dir(),name.c_str(),0700);
        else if(k=='v' && source>=0) {
            ok=moving?!renameat2(source,name.c_str(),dir(),name.c_str(),RENAME_NOREPLACE):copy(source,name,dir(),name);
            if(ok && moving){close(source);source=-1;clipboard.clear();}
        } else if(!has){refresh();return;}
        else if(k==13 || k==10 || k==Right) {
            if(item.folder) {
                int fd=openat(dir(),n.c_str(),O_DIRECTORY|O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
                if(fd>=0 && dirs.size()<64){path.push_back(n);dirs.push_back(fd);selected=0;refresh();return;}
                if(fd>=0)close(fd);
                notice="Cannot enter folder.";return;
            }
            clear_screen();
            if(edit_text(dir(),n))notice="Open a regular text file up to 2 MiB.";
            refresh(n);return;
        } else if(k=='r')ok=!renameat2(dir(),n.c_str(),dir(),name.c_str(),RENAME_NOREPLACE);
        else if(k=='c')ok=copy(dir(),n,dir(),name);
        else if(k=='y' || k=='m') {
            if(item.folder && k=='y'){notice="Only files can be copied. Use Move for folders.";return;}
            if(source>=0)close(source);
            source=fcntl(dir(),F_DUPFD_CLOEXEC,3);moving=k=='m';clipboard=n;
            notice="Choose a folder, then Paste.";return;
        } else {refresh();return;}
        if(ok){fsync(dir());notice="Saved "+name;refresh(name);}
        else {notice="Stopped. Check the name, permissions or free space.";refresh(n);}
    }
};
static string ask_name(int k) {
    clear_screen();
    cout<<cyan<<(k=='f'?"New folder":k=='r'?"Rename to":"New file")<<reset<<"   Enter a name or leave empty to cancel\n\n  "<<flush;
    string name;getline(cin,name);return name;
}
static void files() {
    Cabinet f;
    for(;;) {
        page("FILES AND BACKUPS");
        row(2,"  "+f.location(),cyan);
        if(f.items.empty())row(5,"  Empty folder. N creates a file and F creates a folder.");
        for(size_t i=f.selected/10*10;i<min(f.items.size(),f.selected/10*10+10);i++){
            auto &v=f.items[i];
            row(4+i%10,string(v.folder?"  [+] ":"      ")+v.name+(v.folder?"/":"   "+to_string(v.size)+" B"),i==f.selected?focus:reset);
        }
        row(14,"  "+f.notice,cyan);
        row(15,"  Enter  Open       B  Up folder     N  New file      F  New folder");
        row(16,"  Y  Copy      M  Move      V  Paste      R  Rename      C  Backup");
        row(17,"  Nautica Nano    Ctrl+S Save    Ctrl+X Close    Ctrl+K / U Cut / Paste",muted);
        row(18,"  Q  Back",cyan);
        int k=key();
        if(k=='q')return;
        bool ask=k=='n'||k=='f'||k=='r';
        auto name=ask?ask_name(k):"";
        if(!ask || !name.empty())f.action(k,name);
    }
}
