#pragma once
#include <archive.h>
#include <archive_entry.h>
#include <nlohmann/json.hpp>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <filesystem>
#include <iostream>
#include <fstream>
#include <memory>
#include <set>
#include <array>
#include <vector>
#include <stdexcept>

namespace fs=std::filesystem;
using json=nlohmann::json;
using namespace std::string_literals;
using std::string;
using std::vector;

inline void require(bool ok,const string &why) { if (!ok) throw std::runtime_error(why); }
inline string clean(const string &raw) {
    require(!raw.starts_with('/') && raw.size()<4096 && raw.find('\\')==string::npos &&
            std::none_of(raw.begin(),raw.end(),[](unsigned char c){return c<32||c==127;}),"Unsafe archive path.");
    fs::path result;
    for(const auto &s:fs::path(raw)){
        if(s=="."||s.empty()) continue;
        require(s!=".." && s.string().size()<=255,"Unsafe archive component.");
        result/=s;
    }
    return result;
}

struct Temp {
    fs::path root;
    explicit Temp(fs::path parent) {
        auto name=(parent/".pacific-XXXXXX").string();
        require(mkdtemp(name.data()),"Choose a writable destination.");
        root=name;
    }
    ~Temp(){std::error_code ec;fs::remove_all(root,ec);}
    Temp(const Temp&)=delete;
};

inline void publish(const fs::path &source,const fs::path &dest) {
    require(renameat2(AT_FDCWD,source.c_str(),AT_FDCWD,dest.c_str(),RENAME_NOREPLACE)==0,
            "Choose a new name on a writable disk. Existing items are never replaced.");
}
struct Item {
    string path;
    bool directory,executable;
    int64_t bytes;
};

struct Reader {
    std::unique_ptr<archive,decltype(&archive_read_free)> handle{archive_read_new(),archive_read_free};
    archive *a=handle.get();
    std::set<string> seen;
    int64_t total=0;
    explicit Reader(const fs::path &file) {
        struct stat st{};
        require(lstat(file.c_str(),&st)==0 && S_ISREG(st.st_mode),"Choose a regular archive file.");
        archive_read_support_format_all(a);
        archive_read_support_filter_none(a);
        archive_read_support_filter_gzip(a);
        archive_read_support_filter_bzip2(a);
        archive_read_support_filter_xz(a);
        archive_read_support_filter_zstd(a);
        archive_read_support_filter_rpm(a);
        require(archive_read_open_filename(a,file.c_str(),65536)==ARCHIVE_OK,"Unsupported or damaged archive.");
    }
    template<class Visit> void each(Visit visit,int64_t limit=4LL<<30) {
        for(;;){
            archive_entry *e=nullptr;
            int status=archive_read_next_header(a,&e);
            if(status==ARCHIVE_EOF) break;
            require(status==ARCHIVE_OK && e && archive_entry_pathname_utf8(e),"Damaged archive or unreadable file name.");
            auto path=clean(archive_entry_pathname_utf8(e));
            auto type=archive_entry_filetype(e);
            bool dir=type==AE_IFDIR;
            require((dir||type==AE_IFREG) && !archive_entry_symlink(e) && !archive_entry_hardlink(e)
                    && archive_entry_is_encrypted(e)==0,"Links, encrypted entries and special files are unsupported.");
            if(path.empty() && dir) continue;
            auto size=archive_entry_size(e);
            require(!path.empty() && seen.insert(path).second,"Empty or duplicate archive path.");
            require(seen.size()<=50000 && size>=0 && size<=limit-total,"Archive exceeds the entry or byte limit.");
            total+=size;
            visit(Item{path,dir,(archive_entry_perm(e)&0111)!=0,size});
        }
        require(archive_read_close(a)==ARCHIVE_OK,"Incomplete archive.");
    }
    void copy(const Item &item,const fs::path &target,bool executable=false) {
        if(item.directory){fs::create_directories(target);return;}
        fs::create_directories(target.parent_path());
        int fd=open(target.c_str(),O_WRONLY|O_NOFOLLOW|O_EXCL|O_CREAT|O_CLOEXEC,executable?0700:0600);
        require(fd>=0,"Conflicting file or folder names.");
        int64_t left=item.bytes;
        std::array<char,65536> buf;
        for(;;){
            auto n=archive_read_data(a,buf.data(),buf.size());
            if(n==0)break;
            if(n<0 || n>left || write(fd,buf.data(),n)!=n){close(fd);throw std::runtime_error("Archive data is damaged or the disk is full.");}
            left-=n;
        }
        require(close(fd)==0 && left==0,"Incomplete file.");
    }
};

struct Writer {
    std::unique_ptr<archive,decltype(&archive_write_free)> handle{archive_write_new(),archive_write_free};
    archive *a=handle.get();
    int64_t total=0;
    std::set<string> seen;
    Writer(const fs::path &file,const string &name) {
        int format;
        if(name.ends_with(".zip")) format=archive_write_set_format_zip(a);
        else if(name.ends_with(".7z")) format=archive_write_set_format_7zip(a);
        else {
            format=archive_write_set_format_pax_restricted(a);
            int filter=name.ends_with(".tar.gz") ? archive_write_add_filter_gzip(a):
                name.ends_with(".tar.xz") ? archive_write_add_filter_xz(a):
                name.ends_with(".tar.zst") || name.ends_with(".ppm") ? archive_write_add_filter_zstd(a):
                name.ends_with(".tar") ? ARCHIVE_OK:ARCHIVE_FATAL;
            require(filter==ARCHIVE_OK,"Use .zip, .7z, .tar, .tar.gz, .tar.xz or .tar.zst.");
        }
        require(format==ARCHIVE_OK && archive_write_open_filename(a,file.c_str())==ARCHIVE_OK,"Cannot create archive.");
    }
    void add(const fs::path &file,const string &relative) {
        auto path=clean(relative);
        struct stat st{};
        require(!path.empty() && seen.insert(path).second && lstat(file.c_str(),&st)==0 &&
            (S_ISREG(st.st_mode)||S_ISDIR(st.st_mode)),"Duplicate name, link or special file.");
        bool dir=S_ISDIR(st.st_mode);
        int64_t size=dir?0:st.st_size;
        require(seen.size()<=50000 && size>=0 && size<=(4LL<<30)-total,"Limit of 50,000 entries or 4 GiB exceeded.");
        total+=size;
        std::unique_ptr<archive_entry,decltype(&archive_entry_free)> e(archive_entry_new(),archive_entry_free);
        archive_entry_set_pathname(e.get(),path.c_str());
        archive_entry_set_filetype(e.get(),dir?AE_IFDIR:AE_IFREG);
        archive_entry_set_perm(e.get(),dir||(st.st_mode&0111)?0755:0644);
        archive_entry_set_size(e.get(),size);
        archive_entry_set_mtime(e.get(),st.st_mtime,0);
        require(archive_write_header(a,e.get())==ARCHIVE_OK,"Cannot write archive header.");
        if(!dir) {
            int fd=open(file.c_str(),O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
            struct stat now{};
            if(fd<0 || fstat(fd,&now) || st.st_dev!=now.st_dev || st.st_ino!=now.st_ino){if(fd>=0)close(fd);throw std::runtime_error("Source changed.");}
            std::array<char,65536> buf;
            while(size>0){
                auto n=read(fd,buf.data(),std::min<int64_t>(size,buf.size()));
                if(n<=0 || archive_write_data(a,buf.data(),n)!=n){close(fd);throw std::runtime_error("Could not copy source data.");}
                size-=n;
            }
            close(fd);
        }
        require(archive_write_finish_entry(a)==ARCHIVE_OK,"Archive write failed.");
    }
    void finish(){require(archive_write_close(a)==ARCHIVE_OK,"Could not finish the archive.");}
};
