#include <nlohmann/json.hpp>
#include <libsecret/secret.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <unistd.h>
#include <pwd.h>
#include <sstream>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <regex>
#include <set>
using namespace std;
namespace fs=std::filesystem;
using json=nlohmann::json;
using Args=vector<string>;

static void need(bool ok,const string &why){if(!ok) throw runtime_error(why);}
static string env(const char *key){auto v=getenv(key);return v?v:"";}
static bool visible(const string& s){
    return !s.empty() && s.size()<=4096 && g_utf8_validate(s.data(),s.size(),nullptr)
        && none_of(s.begin(),s.end(),[](unsigned char c){return c<32 || c==127;});
}
static bool label(const string &s){
    static const regex allowed("[a-zA-Z][a-zA-Z0-9_-]{0,47}");
    return regex_match(s,allowed);
}
static fs::path home(){
    fs::path p=env("HOME");
    need(p.is_absolute(),"Home folder is unavailable.");
    return p;
}
static fs::path pathFor(string s){
    if(s.starts_with("~/")) s=home().string()+s.substr(1);
    need(fs::path(s).is_absolute(),"Choose a full path or start with ~/.");
    return s;
}
static string binary(string s){
    if(s.find('/')==string::npos){
        string dir;
        for(istringstream path(env("PATH"));getline(path,dir,':');){
            if(!fs::path(dir).is_absolute())continue;
            auto p=fs::path(dir)/s;
            if(fs::is_regular_file(p) && !access(p.c_str(),X_OK))return p;
        }
        throw runtime_error("Command not found. Choose a program in Apps first or use its full path.");
    }
    auto p=pathFor(s);
    need(fs::is_regular_file(p) && !access(p.c_str(),X_OK),"Choose an executable file.");
    return p;
}

struct Catalog {
    fs::path file;
    int dir;
    json rows=json::object();
    Catalog(bool write){
        auto root=fs::path(env("XDG_CONFIG_HOME"));
        if(!root.is_absolute()) root=home()/".config";
        root/="shoal";
        fs::create_directories(root);
        dir=open(root.c_str(),O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        struct stat st{};
        need(dir>=0 && !fstat(dir,&st) && st.st_uid==getuid() && !(st.st_mode&0022)
             && !flock(dir,write?LOCK_EX:LOCK_SH),"Shoal needs a private settings folder.");
        file=root/"shortcuts.json";
        if(fs::symlink_status(file).type()==fs::file_type::not_found)return;
        need(!lstat(file.c_str(),&st) && S_ISREG(st.st_mode) && st.st_uid==getuid()
             && !(st.st_mode&0077) && st.st_size<=1048576,"Check shortcuts.json permissions and size.");
        rows=json::parse(ifstream(file));
        need(rows.is_object(),"Check shortcuts.json.");
        for(auto& [name,row]:rows.items()){
            string kind=row.at("kind"),value=row.at("value");
            need(label(name) && visible(value) && (kind=="app"||kind=="alias"||kind=="folder"),"Invalid saved shortcut.");
        }
    }
    ~Catalog(){close(dir);}
    void save(){
        string data=rows.dump(2)+"\n";
        need(data.size()<=1048576,"Too many shortcuts.");
        string tmp=file.string()+".XXXXXX";
        int fd=mkstemp(tmp.data());
        need(fd>=0,"Cannot stage settings.");
        bool ok=write(fd,data.data(),data.size())==(ssize_t)data.size() && !fsync(fd);
        if(close(fd) || !ok || rename(tmp.c_str(),file.c_str())){
            unlink(tmp.c_str());throw runtime_error("Could not save shortcuts.");
        }
        need(!fsync(dir),"Check the saved settings before retrying.");
    }
};

static json entry(const string& kind,const string& name,string value){
    need(label(name),"Start with a letter. Use only letters, digits, hyphens or underscores.");
    need(visible(value),"Enter a single line.");
    Args words;
    if(kind=="folder"){
        value=pathFor(value);
        need(fs::is_directory(value),"Choose an existing folder.");
    }else {
        static const set<string> reserved={"shoal","shoal-help","go","up","back","forward","take","with-key","shortcuts","app","cd","exit","let","set","if","else","end","and","or","not","function","return","for","while","begin","switch","case","break","continue","exec","command","builtin","time","true","false"};
        need(!name.starts_with("fish_") && !reserved.contains(name),"That name belongs to the shell.");
        if(kind=="app"){
            value=pathFor(value);
            if(fs::path(value).extension()==".app" && fs::is_regular_file(fs::path(value)/"Contents/Info.plist"))
                words={"/usr/bin/pacific","open",value};
            else words={binary(value)};
        }else{
            need(kind=="alias","Unknown shortcut type.");
            static const regex sensitive("(api[_-]?key|token|password|secret)[= ]|bearer |sk-[a-z0-9]{12}",regex::icase);
            need(!regex_search(value,sensitive),"Use API Keys for credentials.");
            need(value.find_first_of(";|&<>$\x60\n")==string::npos,"Aliases take a command and quoted arguments. Shell code is disabled.");
            gchar **v=nullptr;
            need(g_shell_parse_argv(value.c_str(),nullptr,&v,nullptr),"Check the command and its quotes.");
            for(int i=0;v[i];i++) words.emplace_back(v[i]);
            g_strfreev(v);
            words[0]=binary(words[0]);
        }
    }
    return {{"kind",kind},{"value",value},{"args",words}};
}

// Native Terminal has no graphical environment. Only select a unique private
// seat for an explicit .app launch from the signed-in account.
static bool account(){
    auto user=getpwuid(getuid());
    return user && env("HOME")==user->pw_dir && !getenv("PACIFIC_TEST");
}
static const string runtime="/run/user/"+to_string(getuid());
static void display(){
    if(!account() || env("TERM_PROGRAM")!="Pacific-Native" || getenv("WAYLAND_DISPLAY") || getenv("DISPLAY"))return;
    string seat;
    for(auto &entry:fs::directory_iterator(runtime)){
        auto p=entry.path();
        struct stat st{};
        if(!p.filename().string().starts_with("pacific-seat-") || lstat(p.c_str(),&st) ||
           !S_ISDIR(st.st_mode) || st.st_uid!=getuid() || (st.st_mode&0077) || !fs::is_socket(p/"wayland-0"))continue;
        need(seat.empty(),"More than one desktop is active. Start this app from Applications.");
        seat=p;
    }
    need(!seat.empty(),"No active desktop found.");
    setenv("XDG_RUNTIME_DIR",seat.c_str(),1);
    setenv("WAYLAND_DISPLAY","wayland-0",1);
}
static mode_t originalMask;
[[noreturn]] static void launch(Args words){
    umask(originalMask);
    need(!words.empty() && fs::path(words[0]).is_absolute(),"Missing executable.");
    vector<char*> raw;
    for(auto &word:words)raw.push_back(word.data());
    raw.push_back(nullptr);
    execv(raw[0],raw.data());
    throw runtime_error("Launch failed. Check the executable and its permissions.");
}
static bool keyName(const string& name){
    static const regex r("[A-Z][A-Z0-9_]{0,90}_(KEY|TOKEN|SECRET|PASSWORD)");
    return regex_match(name,r);
}
static void keyring(const Args& a){
    rlimit off{0,0};
    need(!setrlimit(RLIMIT_CORE,&off),"Cannot disable core dumps.");
    // A Native seat has a different bus from the account keyring.
    if(account() && (env("XDG_RUNTIME_DIR").starts_with(runtime+"/pacific-seat-") ||
                     (!getenv("DBUS_SESSION_BUS_ADDRESS") && env("TERM_PROGRAM")=="Pacific-Native"))){
        need(fs::is_socket(runtime+"/bus"),"No account keyring bus.");
        setenv("DBUS_SESSION_BUS_ADDRESS",("unix:path="+runtime+"/bus").c_str(),1);
    }
    const auto schema=secret_schema_new("org.nautica.Shoal",SECRET_SCHEMA_NONE,
        "store",SECRET_SCHEMA_ATTRIBUTE_STRING,"variable",SECRET_SCHEMA_ATTRIBUTE_STRING,nullptr);
    GError *err=nullptr;
    const string unavailable="Keyring unavailable or locked. Unlock the account keyring and try again.";
    if(a[0]=="keys"){
        auto list=secret_password_search_sync(schema,SECRET_SEARCH_ALL,nullptr,&err,"store","shoal",nullptr);
        need(!err,unavailable);
        json rows=json::object();
        for(auto l=list;l;l=l->next){
            auto attrs=secret_retrievable_get_attributes(SECRET_RETRIEVABLE(l->data));
            auto name=(const char*)g_hash_table_lookup(attrs,"variable");
            if(name && keyName(name))rows[name]={{"kind","key"},{"value","System keyring"}};
            g_hash_table_unref(attrs);
        }
        g_list_free_full(list,g_object_unref);
        cout<<rows.dump();
        return;
    }
    need(a.size()>=2 && keyName(a[1]),"Use an uppercase name ending in _KEY, _TOKEN, _SECRET or _PASSWORD.");
    auto name=a[1].c_str();
    if(a[0]=="store"){
        need(a.size()==2 && !isatty(0),"Enter the key in Shoal settings.");
        char value[4097]{};
        cin.read(value,sizeof value);
        auto n=cin.gcount();
        need(n>0 && n<=4096 && g_utf8_validate(value,n,nullptr) && !strpbrk(value,"\r\n"),"Enter a single key of up to 4096 bytes.");
        bool ok=secret_password_store_sync(schema,SECRET_COLLECTION_DEFAULT,("Shoal · "+a[1]).c_str(),
                                          value,nullptr,&err,"store","shoal","variable",name,nullptr);
        explicit_bzero(value,sizeof value);
        need(ok && !err,unavailable);
    }else if(a[0]=="forget"){
        auto ok=secret_password_clear_sync(schema,nullptr,&err,"store","shoal","variable",name,nullptr);
        need(ok && !err,"Could not remove this key. Check the keyring.");
    }else{
        need(a[0]=="inject" && a.size()>=3,"Use with-key NAME command [arguments].");
        Args words(a.begin()+2,a.end());
        words[0]=binary(words[0]);
        auto value=secret_password_lookup_nonpageable_sync(schema,nullptr,&err,"store","shoal","variable",name,nullptr);
        need(!err,unavailable);
        need(value,"No saved key by that name.");
        bool ok=!setenv(name,value,1);
        secret_password_free(value);
        need(ok,"Could not prepare this command.");
        launch(words);
    }
}
int main(int argc,char** argv)try{
    originalMask=umask(0077);
    Args a(argv+1,argv+argc);
    need(!a.empty(),"Expected an operation.");
    string op=a[0];
    if(op=="keys"||op=="store"||op=="forget"||op=="inject"){keyring(a);return 0;}
    Catalog db(op=="save"||op=="remove");
    auto &rows=db.rows;
    if(op=="names"){
        for(auto &[name,row]:rows.items())cout<<row["kind"].get<string>()<<'\t'<<name<<'\n';
        return 0;
    }
    if(op=="run"||op=="location"){
        need(a.size()>=2 && rows.contains(a[1]),"Shortcut not found. Try shortcuts.");
        auto row=rows[a[1]];
        if(op=="location"){
            need(row["kind"]=="folder","Choose a folder shortcut.");
            cout<<row["value"].get<string>()<<'\n';return 0;
        }
        Args words=row.at("args");
        need(!words.empty(),"Use go for folders.");
        if(row["kind"]=="app" && words.size()==3 && words[0]=="/usr/bin/pacific") display();
        words.insert(words.end(),a.begin()+2,a.end());
        launch(words);
    }
    if(op=="save"||op=="remove"){
        need(a.size()==(op=="save"?5:4),"Invalid settings request.");
        string kind=a[1],name=a[2];
        if(rows.contains(name))
            need(rows[name]["kind"]==kind && rows[name]["value"]==a[3],"That name is taken or has changed. Refresh first.");
        else need(a[3].empty() && op=="save","The shortcut was removed. Refresh first.");
        if(op=="save")rows[name]=entry(kind,name,a[4]);
        else rows.erase(name);
        db.save();
    } else need(op=="list","Unknown operation.");
    for(auto &[_,row]:rows.items())row.erase("args");
    cout<<rows.dump();
    return 0;
}catch(const runtime_error &e){
    cerr<<"Shoal: "<<(dynamic_cast<const fs::filesystem_error*>(&e)?"Check file access.":e.what())<<'\n';return 1;
}catch(...){
    cerr<<"Shoal: Cannot read settings. Check shortcuts.json.\n";return 1;
}
