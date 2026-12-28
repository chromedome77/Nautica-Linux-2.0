// Unprivileged, disk-backed image download. Never mount or launch the result.
#include <curl/curl.h>
#include <openssl/evp.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/statvfs.h>
#include <algorithm>
#include <csignal>
#include <iostream>
#include <regex>
using namespace std;
static volatile sig_atomic_t cancel;
struct Stream {
    int fd;
    size_t size=0;
    EVP_MD_CTX *hash=EVP_MD_CTX_new();
    ~Stream(){EVP_MD_CTX_free(hash);close(fd);}
    static size_t data(char *p,size_t unit,size_t n,void *ctx) {
        auto &s=*static_cast<Stream*>(ctx);
        size_t total=unit*n;
        if(cancel || total>(2ULL<<30)-s.size || write(s.fd,p,total)!=ssize_t(total) ||
           EVP_DigestUpdate(s.hash,p,total)!=1)return 0;
        s.size+=total;return total;
    }
    static int progress(void*,curl_off_t total,curl_off_t now,curl_off_t,curl_off_t) {
        static curl_off_t shown=-1;
        if((now>>20)!=shown) {
            shown=now>>20;
            cout<<"\r  "<<shown<<" MiB";
            if(total>0)cout<<" of "<<(total>>20)<<" MiB";
            cout<<"    Ctrl+C cancels"<<flush;
        }
        return cancel;
    }
};
static bool fetch(const string &url,string digest,const string &to){
    if(!regex_match(to,regex("[A-Za-z0-9][A-Za-z0-9_.-]{0,72}\\.(iso|img)")) ||
       !regex_match(digest,regex("[0-9a-fA-F]{64}")) || url.size()>2048 || !url.starts_with("https://")) {
        cout<<"Use an HTTPS link, 64 hexadecimal digits and a simple .iso or .img name.\n";return false;
    }
    transform(digest.begin(),digest.end(),digest.begin(),[](unsigned char c){return tolower(c);});
    if(!access(to.c_str(),F_OK)){cout<<"That file already exists.\n";return false;}
    struct statvfs disk{};
    if(statvfs(".",&disk))return false;
    auto space=uint64_t(disk.f_bavail)*disk.f_frsize;
    if(space<(16<<20))return false;
    char tmp[]=".image-XXXXXX";
    Stream s{mkstemp(tmp)};
    if(s.fd<0)return false;
    CURL *curl=curl_easy_init();
    bool ok=false;
    if(curl && s.hash && EVP_DigestInit_ex(s.hash,EVP_sha256(),nullptr)==1) {
        curl_easy_setopt(curl,CURLOPT_URL,url.c_str());
        curl_easy_setopt(curl,CURLOPT_CAINFO,access("/etc/nautica-ca.crt",R_OK)?"/etc/ssl/certs/ca-certificates.crt":"/etc/nautica-ca.crt");
        curl_easy_setopt(curl,CURLOPT_PROTOCOLS_STR,"https");
        curl_easy_setopt(curl,CURLOPT_REDIR_PROTOCOLS_STR,"https");
        curl_easy_setopt(curl,CURLOPT_DISALLOW_USERNAME_IN_URL,1L);
        curl_easy_setopt(curl,CURLOPT_FOLLOWLOCATION,1L);
        curl_easy_setopt(curl,CURLOPT_MAXREDIRS,5L);
        curl_easy_setopt(curl,CURLOPT_CONNECTTIMEOUT,15L);
        curl_easy_setopt(curl,CURLOPT_LOW_SPEED_LIMIT,1024L);
        curl_easy_setopt(curl,CURLOPT_LOW_SPEED_TIME,45L);
        curl_easy_setopt(curl,CURLOPT_FAILONERROR,1L);
        curl_easy_setopt(curl,CURLOPT_MAXFILESIZE_LARGE,curl_off_t(min<uint64_t>(space-(8<<20),2ULL<<30)));
        curl_easy_setopt(curl,CURLOPT_WRITEFUNCTION,Stream::data);
        curl_easy_setopt(curl,CURLOPT_WRITEDATA,&s);
        curl_easy_setopt(curl,CURLOPT_NOPROGRESS,0L);
        curl_easy_setopt(curl,CURLOPT_XFERINFOFUNCTION,Stream::progress);
        auto code=curl_easy_perform(curl);
        unsigned char result[EVP_MAX_MD_SIZE];unsigned n=0;
        if(code!=CURLE_OK)cout<<"\n"<<curl_easy_strerror(code);
        else if(EVP_DigestFinal_ex(s.hash,result,&n)==1){
            string hex;
            for(unsigned i=0;i<n;i++)for(int b:{result[i]>>4,result[i]&15})hex+="0123456789abcdef"[b];
            if(hex!=digest)cout<<"\nChecksum mismatch.";
            else ok=!cancel && s.size && !fsync(s.fd) && !renameat2(AT_FDCWD,tmp,AT_FDCWD,to.c_str(),RENAME_NOREPLACE);
        }
    }
    curl_easy_cleanup(curl);
    if(!ok)unlink(tmp);
    cout<<(ok?"\nVerified and saved ":"\nNo image saved. ")<<(ok?to:"")<<"\n";
    return ok;
}
int main(int argc,char **argv) {
    if(!geteuid())return 1;
    signal(SIGINT,[](int){cancel=1;});
    if(argc==2 && string(argv[1])=="--test"){
        auto *c=curl_easy_init();
        if(!c)return 1;
        curl_easy_setopt(c,CURLOPT_CAINFO,"/etc/nautica-ca.crt");
        curl_easy_setopt(c,CURLOPT_URL,"https://example.org/");
        curl_easy_setopt(c,CURLOPT_NOBODY,1L);
        curl_easy_setopt(c,CURLOPT_FAILONERROR,1L);
        curl_easy_setopt(c,CURLOPT_TIMEOUT,10L);
        auto code=curl_easy_perform(c);
        curl_easy_cleanup(c);
        return code!=CURLE_OK;
    }
    if(argc==4)return !fetch(argv[1],argv[2],argv[3]);
    string url,hash,to;
    cout<<"  Download a disk image    /    2 GiB maximum\n\n  Use the publisher's SHA-256. Empty input cancels.\n  HTTPS URL   ";
    if(!getline(cin,url)||url.empty())return 1;
    cout<<"  SHA-256     ";if(!getline(cin,hash)||hash.empty())return 1;
    cout<<"  File name   ";if(!getline(cin,to)||to.empty())return 1;
    return !fetch(url,hash,to);
}
