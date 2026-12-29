#include "archive.hpp"
int main(int argc,char **argv) try {
    umask(0077);
    setlocale(LC_ALL,"C.UTF-8");
    require(argc>=3,"Use list, test, create or extract.");
    string command=argv[1];
    auto file=fs::absolute(argv[2]);
    if(command=="create" && argc>=4){
        require(!file.string().ends_with(".ppm"),"Use Pacific Installer for desktop packages.");
        Temp scratch(file.parent_path());
        Writer writer(scratch.root/"new",file.filename());
        for(int i=3;i<argc;i++){
            auto source=fs::absolute(argv[i]).lexically_normal();
            require(!source.filename().empty() && !fs::canonical(scratch.root).string().starts_with(fs::canonical(source).string()+"/"),
                    "Save outside the folders being compressed.");
            writer.add(source,source.filename());
            if(fs::is_directory(source)) for(auto &child:fs::recursive_directory_iterator(source))
                writer.add(child.path(),child.path().lexically_relative(source.parent_path()));
        }
        writer.finish();
        publish(scratch.root/"new",file);
    } else if(command=="extract" && argc>=4) {
        fs::path dest=fs::absolute(argv[3]);
        Temp scratch(dest.parent_path());
        std::set<string> selected(argv+4,argv+argc);
        Reader reader(file);
        int entries=0;
        reader.each([&](const Item &item){
            if(!selected.empty()) {
                fs::path p=item.path;
                while(!p.empty() && !selected.contains(p.string())) p=p.parent_path();
                if(p.empty())return;
            }
            reader.copy(item,scratch.root/item.path);
            entries++;
        });
        require(entries>0,"No matching items.");
        publish(scratch.root,dest);
    } else {
        require(command=="list"||command=="test","Unknown action.");
        Reader reader(file);
        json result=json::array();
        reader.each([&](const Item &item){
            if(command=="list")result.push_back({{"path",item.path},{"bytes",item.bytes},{"directory",item.directory}});
            else {
                std::array<char,65536> buf;
                int64_t left=item.bytes;
                for(;;) {
                    auto n=archive_read_data(reader.a,buf.data(),buf.size());
                    if(!n)break;
                    require(n>0 && n<=left,"Corrupt file data.");
                    left-=n;
                }
                require(!left,"An entry is incomplete.");
            }
        });
        if(command=="list")std::cout<<result.dump();
    }
} catch(const std::exception &e){std::cout<<e.what()<<'\n';return 1;}
