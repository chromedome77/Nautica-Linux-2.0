#include "archive.hpp"
#include <openssl/evp.h>
#include <sys/wait.h>
#include <elf.h>
#include <sstream>
#include <map>

static void save(const fs::path& path,const string& text) {
    std::ofstream out(path,std::ios::binary);
    out<<text;out.close();require(out.good(),"Could not save metadata.");
}
static string load(const fs::path& file) {
    require(fs::file_size(file)<=65536,"Oversized metadata.");
    std::ifstream stream(file);
    return {std::istreambuf_iterator<char>(stream),{}};
}
static string digest(const fs::path& file) {
    std::unique_ptr<EVP_MD_CTX,decltype(&EVP_MD_CTX_free)> ctx(EVP_MD_CTX_new(),EVP_MD_CTX_free);
    require(ctx && EVP_DigestInit_ex(ctx.get(),EVP_sha256(),nullptr)==1,"Checksum unavailable.");
    std::ifstream stream(file,std::ios::binary);
    std::array<char,65536> buf;
    while(stream.read(buf.data(),buf.size()) || stream.gcount())
        require(EVP_DigestUpdate(ctx.get(),buf.data(),stream.gcount())==1,"Checksum failed.");
    unsigned char hash[32];unsigned size=0;
    require(stream.eof() && EVP_DigestFinal_ex(ctx.get(),hash,&size)==1 && size==32,"Could not read package.");
    string result,hex="0123456789abcdef";
    for(auto byte:hash){result+=hex[byte>>4];result+=hex[byte&15];}
    return result;
}
static void program(const fs::path& file){
    Elf64_Ehdr h{};
    std::ifstream src(file,std::ios::binary);
    src.read(reinterpret_cast<char*>(&h),sizeof h);
    require(src && !memcmp(h.e_ident,ELFMAG,SELFMAG) && h.e_ident[EI_CLASS]==ELFCLASS64 &&
        h.e_ident[EI_DATA]==ELFDATA2LSB && h.e_machine==EM_X86_64 && (h.e_type==ET_DYN||h.e_type==ET_EXEC)
        && h.e_entry && h.e_phnum && h.e_phoff<fs::file_size(file),"This desktop app needs an x86-64 Linux executable.");
}
static bool simple(const string &s) {
    return !s.empty() && s.size()<=85 && isalnum((unsigned char)s[0]) &&
        std::all_of(s.begin(),s.end(),[](unsigned char c){return isalnum(c)||c=='.'||c=='_'||c=='-';});
}
static std::map<string,string> entry(const fs::path &file){
    std::map<string,string> fields;
    std::istringstream input(load(file));
    string line;bool main=false;
    while(std::getline(input,line)){
        if(!line.empty() && line.back()=='\r')line.pop_back();
        if(line.starts_with("[")){main=line=="[Desktop Entry]";continue;}
        auto equal=line.find('=');
        if(main && equal!=string::npos)
            require(fields.emplace(line.substr(0,equal),line.substr(equal+1)).second,"Ambiguous launcher.");
    }
    require(fields["Type"]=="Application" && fields["Terminal"]!="true" && fields["Hidden"]!="true" &&
        fields["NoDisplay"]!="true" && fields["DBusActivatable"]!="true","Only visible, standalone desktop apps are supported.");
    return fields;
}
static string xml(const string& text) {
    string result;
    for(unsigned char c:text){
        require(c>=32 && c!=127,"Invalid metadata.");
        if(c=='&')result+="&amp;";else if(c=='<')result+="&lt;";else if(c=='>')result+="&gt;";else result+=c;
    }
    return result;
}
static void buildSource(const fs::path &source,const fs::path &output) {
    auto ext=source.extension();
    require(ext==".swift"||ext==".cpp"||ext==".rs","Choose a single local .swift, .cpp or .rs source file.");
    require(fs::is_regular_file(fs::symlink_status(source)) && fs::file_size(source)<=(4<<20),"Choose a regular source file under 4 MiB.");
    Temp stage(fs::temp_directory_path());
    auto input="App"+ext.string();
    fs::copy_file(source,stage.root/input);
    fs::create_directory(stage.root/"out");
    vector<string> args={"/usr/bin/timeout","120","/usr/bin/bwrap","--die-with-parent","--new-session","--unshare-all",
        "--clearenv","--setenv","PATH","/usr/bin","--setenv","HOME","/tmp","--setenv","LC_ALL","C.UTF-8",
        "--ro-bind","/usr","/usr","--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64","--symlink","usr/bin","/bin",
        "--proc","/proc","--dev","/dev","--tmpfs","/tmp","--ro-bind",(stage.root/input).string(),"/"+input,
        "--bind",(stage.root/"out").string(),"/out","--chdir","/tmp"};
    if(ext==".swift")args.insert(args.end(),{"/usr/bin/swiftc","-parse-as-library"});
    if(ext==".cpp")args.insert(args.end(),{"/usr/bin/g++","-std=c++20"});
    if(ext==".rs"){
        fs::path rust=fs::path(getenv("HOME"))/".rustup/toolchains/stable-x86_64-unknown-linux-gnu";
        if(fs::exists("/usr/bin/rustc"))args.push_back("/usr/bin/rustc");
        else args.insert(args.end(),{"--ro-bind",rust.string(),"/rust","/rust/bin/rustc"});
        args.push_back("--edition=2024");
    }
    args.insert(args.end(),{"/"+input,"-o","/out/app"});
    vector<char*> argv;
    for(auto &s:args)argv.push_back(s.data());
    argv.push_back(nullptr);
    auto child=fork();
    if(!child){execv(argv[0],argv.data());_exit(127);}
    int status;
    require(child>0 && waitpid(child,&status,0)==child && WIFEXITED(status) && WEXITSTATUS(status)==0,
        "Build failed. Check the compiler, source and availability of isolated builds.");
    auto result=stage.root/"out/app";
    require(fs::is_regular_file(fs::symlink_status(result)) && fs::file_size(result)<=(256<<20),"Invalid build product.");
    program(result);
    fs::copy_file(result,output,fs::copy_options::overwrite_existing);
}
struct Package {
    Temp temp{fs::temp_directory_path()};
    fs::path payload=temp.root/"Files";
    string format,desktop,exe,name,version="unknown",method="Imported binary",checksum,dependencies;
    vector<string> files;
    bool ppm=false;
    void debian(fs::path& file){
        format="Debian";
        Reader deb(file);
        bool data=false,control=false,marker=false;
        deb.each([&](const Item &i){
            if(i.path=="debian-binary"){deb.copy(i,temp.root/"version");marker=load(temp.root/"version")=="2.0\n";}
            else if(i.path.starts_with("data.tar")){deb.copy(i,temp.root/"payload");data=true;}
            else if(i.path.starts_with("control.tar")){deb.copy(i,temp.root/"control");control=true;}
            else throw std::runtime_error("Unexpected Debian package member.");
        },1LL<<30);
        require((archive_format(deb.a)&ARCHIVE_FORMAT_BASE_MASK)==ARCHIVE_FORMAT_AR && data && control && marker,"Invalid Debian package.");
        Reader meta(temp.root/"control");
        meta.each([&](const Item &i){
            if(i.path=="control")meta.copy(i,temp.root/"info");
            else require(i.path=="md5sums"||i.path=="shlibs"||i.path=="symbols","Unsupported Debian install hooks or configuration.");
        },8LL<<20);
        std::istringstream info(load(temp.root/"info"));
        string line;
        while(std::getline(info,line)){
            if(line.starts_with("Version: "))version=line.substr(9);
            if(line.starts_with("Depends: "))dependencies=line.substr(9);
        }
        file=temp.root/"payload";
    }
    explicit Package(fs::path file) {
        require(fs::is_regular_file(fs::symlink_status(file)) && fs::file_size(file)<=(1ULL<<30),"Choose a package under 1 GiB.");
        // Review the exact bytes we hash. Never invoke an input's commands or scriptlets.
        auto original=file.filename().string();
        fs::copy_file(file,temp.root/"source");
        file=temp.root/"source";checksum=digest(file);
        if(original.ends_with(".deb"))debian(file);
        else if(original.ends_with(".rpm")) {
            format="RPM";
            std::ifstream stream(file,std::ios::binary);
            std::array<unsigned char,4> magic{};
            stream.read((char*)magic.data(),4);
            require(magic==std::array<unsigned char,4>{0xed,0xab,0xee,0xdb},"Missing RPM header.");
        } else if(original.ends_with(".ppm")){format="Pacific";ppm=true;}
        else if(original.find(".pkg.tar")!=string::npos)format="Pacman";
        else throw std::runtime_error("Choose .deb, .rpm, .pkg.tar.zst or .ppm.");
        Reader r(file);
        r.each([&](const Item &i){
            if(i.directory)return;
            auto path=i.path;
            if(ppm){
                if(path=="Pacific.json"){r.copy(i,temp.root/"manifest");return;}
                require(path.starts_with("Files/"),"Invalid Pacific package.");
                path.erase(0,6);
            }
            if(format=="Pacman"){
                if(path==".PKGINFO"){r.copy(i,temp.root/"info");return;}
                if(path==".BUILDINFO" || path==".MTREE")return;
            }
            bool launcher=path.starts_with("usr/share/applications/") && path.ends_with(".desktop");
            bool allowed=launcher || path.starts_with("usr/bin/") || path.starts_with("opt/") ||
                path.starts_with("usr/share/icons/") || path.starts_with("usr/share/pixmaps/") ||
                path.starts_with("usr/share/licenses/") || path.starts_with("usr/share/doc/") ||
                path.starts_with("usr/share/locale/") || path.starts_with("usr/share/metainfo/") || path.starts_with("usr/share/appdata/");
            require(allowed,"This package needs non-app files or system integration. Desktop apps only.");
            if(launcher){
                require(desktop.empty(),"Choose a package with one desktop launcher.");
                desktop=path;
            }
            require(files.size()<20000,"Too many package files.");
            files.push_back(path);
            r.copy(i,payload/path);
        },1LL<<30);
        if(format=="Pacman"){
            require(fs::is_regular_file(temp.root/"info"),"Missing .PKGINFO.");
            std::istringstream info(load(temp.root/"info"));
            string line;
            while(std::getline(info,line)){
                if(line.starts_with("pkgver = "))version=line.substr(9);
                if(line.starts_with("depend = "))dependencies+=(dependencies.empty()?"":", ")+line.substr(9);
            }
        }
        require(!desktop.empty(),"No standalone desktop launcher was found.");
        auto fields=entry(payload/desktop);
        name=fields["Name"];
        require(!name.empty() && name.size()<=90 && !name.starts_with('.') && name.find_first_of("/\\\"$%")==string::npos && name.find(char(96))==string::npos,"Unsupported display name.");
        xml(name);
        std::istringstream command(fields["Exec"]);
        string token,arg,extra;command>>token>>arg>>extra;
        require(extra.empty() && (arg.empty()||arg=="%f"||arg=="%F"||arg=="%u"||arg=="%U"),"Launchers with wrappers or custom arguments need a port.");
        exe=token.starts_with("/")?token.substr(1):"usr/bin/"+token;
        require(clean(exe)==exe && simple(fs::path(exe).filename()) &&
            (fs::path(exe).parent_path()=="usr/bin" || exe.starts_with("opt/")),"Invalid executable location.");
        for(auto &f:files)if(f.starts_with("usr/bin/"))require(f==exe,"Packages with extra commands are not supported.");
        program(payload/exe);
        if(ppm){
            const auto manifest=json::parse(load(temp.root/"manifest"),[](int depth,json::parse_event_t,json&){
                require(depth<=3,"Unexpected nested metadata.");return true;
            });
            require(manifest.at("schema")==1 && manifest.at("desktop")==desktop && manifest.at("program")==exe &&
                manifest.at("digest")==digest(payload/exe),"Pacific package metadata or executable checksum failed.");
            version=manifest.at("version").get<string>();
            dependencies=manifest.at("dependencies").get<string>();
            method=manifest.at("method").get<string>();
            require(method=="Imported binary"||method=="Local Swift build"||method=="Local Rust build"||method=="Local C++ build","Unknown package type.");
        }
        require(!version.empty() && version.size()<=80 && dependencies.size()<=4096,"Invalid version or dependencies.");
        xml(version);
    }
    json report()const{
        return {{"format",format},{"name",name},{"version",version},{"method",method},{"program",exe},{"checksum",checksum},
                {"dependencies",dependencies},{"files",files}};
    }
    void repack(const fs::path &dest,const string &source){
        require(dest.extension()==".ppm","Choose a new .ppm file.");
        if(!source.empty()){
            buildSource(source,payload/exe);
            method=source.ends_with(".swift")?"Local Swift build":source.ends_with(".rs")?"Local Rust build":"Local C++ build";
            dependencies="";
        }
        json manifest={{"schema",1},{"desktop",desktop},{"program",exe},{"method",method},{"version",version},
                       {"dependencies",dependencies},{"digest",digest(payload/exe)}};
        save(temp.root/"metadata",manifest.dump());
        Temp staging(dest.parent_path());
        Writer writer(staging.root/"archive","app.ppm");
        writer.add(temp.root/"metadata","Pacific.json");
        for(auto &f:files)writer.add(payload/f,"Files/"+f);
        writer.finish();
        publish(staging.root/"archive",dest);
    }
    fs::path install(){
        require(ppm && geteuid()!=0 && getenv("HOME"),"Install a .ppm from a regular desktop account.");
        fs::path home=getenv("HOME");
        require(home.is_absolute() && home!="/home/app" && home!="/" && fs::canonical(home)==home,
            "Installation requires access to your Applications folder. Use the host command with the reviewed .ppm file.");
        auto apps=home/"Applications";
        fs::create_directories(apps);
        require(fs::canonical(apps)==apps && apps.string().find_first_of("\n\r\t\"$%\\")==string::npos &&
                apps.string().find(char(96))==string::npos,"Applications must be a local directory.");
        auto stem=fs::path(desktop).stem().string();
        require(simple(stem),"Unsupported desktop identifier.");
        string id="local.ppm.App";
        for(unsigned char c:stem)id+=isalnum(c)?char(c):'-';
        auto target=apps/(name+".app");
        Temp stage(apps);
        auto contents=stage.root/"Contents";
        fs::create_directories(contents/"MacOS");
        auto resources=contents/"Resources";
        fs::create_directories(resources);
        for(auto &f:files){
            auto out=f==exe?contents/"MacOS/App":resources/f;
            fs::create_directories(out.parent_path());
            fs::copy_file(payload/f,out);
            fs::permissions(out,f==exe?fs::perms::owner_all:fs::perms::owner_read|fs::perms::owner_write);
        }
        save(resources/"Receipt.json",report().dump(2));
        string plist="<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>";
        for(auto &[k,v]:std::map<string,string>{{"CFBundleName",name},{"CFBundleDisplayName",name},{"CFBundleIdentifier",id},
            {"CFBundleShortVersionString",version},{"CFBundleVersion","1"},{"CFBundleExecutable","App"},{"CFBundlePackageType","APPL"},
            {"CFBundleDeveloperName","Upstream publisher unverified"},{"PKConvertedFrom","Pacific Installer · "+method}})
            plist+="<key>"+k+"</key><string>"+xml(v)+"</string>";
        save(contents/"Info.plist",plist+"</dict></plist>");
        auto dir=home/".local/share/applications";
        for(auto folder:{home/".local",home/".local/share",dir}) {
            if(!fs::exists(folder))fs::create_directory(folder);
            require(fs::canonical(folder)==folder,"A launcher folder is redirected.");
        }
        Temp registration(dir);
        auto launcher=registration.root/"new";
        save(launcher,"[Desktop Entry]\nType=Application\nName="+name+"\nExec=/usr/bin/pacific open \""+target.string()+"\" %F\nTerminal=false\nX-Pacific-Bundle="+target.string()+"\nX-Pacific-Converted=true\nCategories=Utility;\n");
        publish(stage.root,target);
        try {publish(launcher,dir/(id+".desktop"));}
        catch(...){renameat2(AT_FDCWD,target.c_str(),AT_FDCWD,stage.root.c_str(),RENAME_NOREPLACE);throw;}
        return target;
    }
};
int main(int argc,char **argv)try{
    umask(0077);
    setlocale(LC_ALL,"C.UTF-8");
    require(geteuid()!=0 && argc>=3,"Usage: ppm inspect FILE | ppm build FILE DEST.ppm [LOCAL_SOURCE] | ppm install FILE.ppm");
    string action=argv[1];
    Package p(fs::absolute(argv[2]));
    if(action=="inspect" && argc==3)std::cout<<p.report().dump(2)<<'\n';
    else if(action=="build" && (argc==4 || argc==5)){
        p.repack(fs::absolute(argv[3]),argc==5?argv[4]:"");
        std::cout<<"Created "<<argv[3]<<'\n';
    } else if(action=="install" && argc==3){
        require(p.ppm && isatty(STDIN_FILENO),"Review a .ppm in an interactive host terminal.");
        std::cout<<p.report().dump(2)<<"\nUnverified publisher. Install this app in your Applications folder? [y/N] "<<std::flush;
        string reply;
        if(!std::getline(std::cin,reply) || (reply!="y" && reply!="Y"))return 1;
        std::cout<<"Installed "<<p.install().string()<<'\n';
    }
    else {
        require(argc>=4 && p.checksum==argv[3],"The package changed. Inspect it again.");
        if(action=="pack"&&(argc==5||argc==6))p.repack(fs::absolute(argv[4]),argc==6?argv[5]:"");
        else if(action=="install" && argc==4)std::cout<<p.install().string();
        else throw std::runtime_error("Invalid package action.");
    }
}catch(const std::exception &e){std::cout<<e.what()<<'\n';return 1;}
