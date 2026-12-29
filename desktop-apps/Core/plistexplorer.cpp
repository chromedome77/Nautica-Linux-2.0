#include <plist/plist.h>
#include <libxml/parser.h>
#include <set>
#include <nlohmann/json.hpp>
#include <openssl/sha.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <charconv>
#include <cmath>
#include <iostream>
#include <memory>
#include <ctime>
using namespace std;
using J=nlohmann::json;
using Node=unique_ptr<void,decltype(&plist_free)>;
const size_t limit=8*1024*1024;
void check(bool ok,const char* why){if(!ok)throw runtime_error(why);}
string hexdata(const char* ptr,size_t n){
    static const char* digit="0123456789ABCDEF";
    string out;
    for(size_t i=0;i<n;i++){unsigned char v=ptr[i];out+=digit[v>>4];out+=digit[v&15];}
    return out;
}
string version(const string& raw){
    unsigned char hash[SHA256_DIGEST_LENGTH];
    SHA256(reinterpret_cast<const unsigned char*>(raw.data()),raw.size(),hash);
    return hexdata(reinterpret_cast<char*>(hash),sizeof(hash));
}
string readFile(const string& path,struct stat& info){
    int fd=open(path.c_str(),O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    check(fd>=0 && !fstat(fd,&info) && S_ISREG(info.st_mode),"Choose a regular, readable file.");
    check(info.st_size>0 && size_t(info.st_size)<=limit,"Choose a nonempty property list up to 8 MB.");
    string s(info.st_size,'\0');
    check(read(fd,s.data(),s.size())==info.st_size,"Could not read the complete file.");
    close(fd);return s;
}
void flatten(plist_t p,J& rows,int depth,string key){
    check(p && depth<=64 && rows.size()<50000,"Limit reached. Use at most 50,000 items and 64 levels.");
    auto row=[&](string kind,string value=""){rows.push_back({{"key",key},{"kind",kind},{"value",value},{"depth",depth}});};
    uint64_t n=0;int64_t i=0;
    switch(plist_get_node_type(p)){
      case PLIST_DICT:{
        row("Dictionary");plist_dict_iter it=nullptr;plist_dict_new_iter(p,&it);
        for(;;){char* name=nullptr;plist_t child=nullptr;plist_dict_next_item(p,it,&name,&child);if(!child)break;
            string k=name;plist_mem_free(name);flatten(child,rows,depth+1,k);}
        plist_mem_free(it);break;
      }
      case PLIST_ARRAY:
        row("Array");for(unsigned j=0;j<plist_array_get_size(p);j++)flatten(plist_array_get_item(p,j),rows,depth+1,to_string(j));break;
      case PLIST_STRING:{auto v=plist_get_string_ptr(p,&n);row("String",string(v?v:"",n));break;}
      case PLIST_BOOLEAN:{uint8_t b=0;plist_get_bool_val(p,&b);row("Boolean",b?"YES":"NO");break;}
      case PLIST_INT:
        if(plist_int_val_is_negative(p)){plist_get_int_val(p,&i);row("Integer",to_string(i));}
        else {plist_get_uint_val(p,&n);row("Integer",to_string(n));}break;
      case PLIST_REAL:{double d;plist_get_real_val(p,&d);check(isfinite(d),"Non-finite real numbers cannot be edited.");row("Real",J(d).dump());break;}
      case PLIST_DATE:{plist_get_unix_date_val(p,&i);
        Node seconds(plist_new_unix_date(i),plist_free);
        check(plist_compare_node_value(p,seconds.get()),"This date requires fractional seconds. Editing would lose precision.");
        time_t t=i;char b[48];auto tm=gmtime(&t);
        check(tm && strftime(b,sizeof b,"%Y-%m-%dT%H:%M:%SZ",tm),"Invalid date.");row("Date",b);break;}
      case PLIST_DATA:{auto v=plist_get_data_ptr(p,&n);row("Data",hexdata(v,n));break;}
      case PLIST_UID:plist_get_uid_val(p,&n);row("UID",to_string(n));break;
      default:throw runtime_error("Unsupported object type.");
    }
}
template<class T>T number(const string& s){
    T v{};auto end=s.data()+s.size();auto r=from_chars(s.data(),end,v);
    check(r.ec==errc{} && r.ptr==end && isfinite(v),"Invalid number for this type.");return v;
}
Node makeNode(const J& rows,size_t& pos,int depth,bool binary){
    check(depth<=64 && rows.at(pos).at("depth")==depth,"Invalid nesting.");
    const auto& item=rows.at(pos++);
    string type=item.at("kind"),value=item.at("value");
    check(value.find('\0')==string::npos,"A string contains a null character.");
    plist_t p=nullptr;
    if(type=="Dictionary" || type=="Array"){
        bool dict=type=="Dictionary";Node parent(dict?plist_new_dict():plist_new_array(),plist_free);
        while(pos<rows.size() && rows[pos]["depth"]>depth){
            string key=rows[pos].at("key");
            auto child=makeNode(rows,pos,depth+1,binary);
            if(dict){
                check(key.find('\0')==string::npos && !plist_dict_get_item(parent.get(),key.c_str()),"Dictionary keys must be unique.");
                plist_dict_set_item(parent.get(),key.c_str(),child.release());
            }else plist_array_append_item(parent.get(),child.release());
        }
        return parent;
    }
    if(type=="String")p=plist_new_string(value.c_str());
    else if(type=="Boolean"){
        check(value=="YES" || value=="NO","Use YES or NO for a Boolean.");p=plist_new_bool(value=="YES");
    }else if(type=="Integer")p=value.starts_with("-")?plist_new_int(number<int64_t>(value)):plist_new_uint(number<uint64_t>(value));
    else if(type=="Real")p=plist_new_real(number<double>(value));
    else if(type=="UID"){check(binary,"UID values require binary format.");p=plist_new_uid(number<uint64_t>(value));}
    else if(type=="Date"){
        tm date{};char out[48];auto end=strptime(value.c_str(),"%Y-%m-%dT%H:%M:%SZ",&date);time_t t=timegm(&date);
        check(end && !*end && strftime(out,sizeof out,"%Y-%m-%dT%H:%M:%SZ",&date) && value==out,"Use a valid UTC date like 2026-01-01T12:00:00Z.");
        p=plist_new_unix_date(t);
    }else if(type=="Data"){
        string raw;check(value.size()%2==0,"Use pairs of hexadecimal digits.");
        for(size_t j=0;j<value.size();j+=2){unsigned v=0;auto e=value.data()+j+2;auto r=from_chars(e-2,e,v,16);
            check(r.ec==errc{} && r.ptr==e,"Invalid hexadecimal data.");raw+=char(v);}
        p=plist_new_data(raw.data(),raw.size());
    }
    check(p,"Unknown value type.");return Node(p,plist_free);
}
// libplist can coalesce duplicate keys and accept a truncated XML document.
void validateXML(xmlNode* node,int depth){
    check(node && depth<=64,"Expected a property list of at most 64 levels.");
    string tag=reinterpret_cast<const char*>(node->name);
    auto child=xmlFirstElementChild(node);
    if(tag=="dict" || tag=="array"){
        set<string> seen;
        while(child){
            if(tag=="dict"){
                check(xmlStrEqual(child->name,BAD_CAST "key") && !xmlFirstElementChild(child),"Expected a dictionary key.");
                unique_ptr<xmlChar,xmlFreeFunc> name(xmlNodeGetContent(child),xmlFree);
                check(name && seen.emplace(reinterpret_cast<const char*>(name.get())).second,"Duplicate dictionary key.");
                child=xmlNextElementSibling(child);
            }
            validateXML(child,depth+1);
            child=xmlNextElementSibling(child);
        }
    }else{
        check(!child && (tag=="true" || tag=="false" || tag=="integer" || tag=="real" || tag=="data" || tag=="date" || tag=="string"),"Invalid property list value.");
    }
}
J decode(const string& bytes){
    plist_t p=nullptr;bool bin=bytes.starts_with("bplist00");
    if(!bin){
        unique_ptr<xmlDoc,decltype(&xmlFreeDoc)> doc(xmlReadMemory(bytes.data(),bytes.size(),nullptr,nullptr,
            XML_PARSE_NO_XXE|XML_PARSE_NONET|XML_PARSE_NOERROR|XML_PARSE_NOWARNING),xmlFreeDoc);
        auto root=doc?xmlDocGetRootElement(doc.get()):nullptr;
        check(root && xmlStrEqual(root->name,BAD_CAST "plist") && xmlChildElementCount(root)==1 &&
              (!doc->intSubset || !doc->intSubset->children),"Expected a complete XML property list with one root.");
        validateXML(xmlFirstElementChild(root),0);
    }
    auto result=bin?plist_from_bin(bytes.data(),bytes.size(),&p):plist_from_xml(bytes.data(),bytes.size(),&p);
    Node root(p,plist_free);check(!result && p,"Could not read this XML or binary property list.");
    J rows=J::array();flatten(p,rows,0,"Root");
    return {{"binary",bin},{"rows",rows},{"digest",version(bytes)}};
}
void publish(string path,const string& bytes,const string& expected){
    struct stat before{},now{};
    if(!expected.empty()){
        check(version(readFile(path,before))==expected,"This file changed on disk. Reopen it or save a copy.");
        check(before.st_nlink==1 && before.st_uid==geteuid() && (before.st_mode&0200),"This file is read-only. Save a copy.");
    }
    string tmp=path+".new.XXXXXX";int fd=mkstemp(tmp.data());
    check(fd>=0,"Cannot write here. Choose a writable folder.");
    try{
        check(write(fd,bytes.data(),bytes.size())==ssize_t(bytes.size()) && (expected.empty() || !fchmod(fd,before.st_mode&0777)) && !fsync(fd),"Unable to write the complete file.");
        if(expected.empty())check(!renameat2(AT_FDCWD,tmp.c_str(),AT_FDCWD,path.c_str(),RENAME_NOREPLACE),"Choose a new file name. The destination already exists or is unavailable.");
        else check(!lstat(path.c_str(),&now) && now.st_dev==before.st_dev && now.st_ino==before.st_ino &&
             now.st_ctim.tv_sec==before.st_ctim.tv_sec && now.st_ctim.tv_nsec==before.st_ctim.tv_nsec &&
             !rename(tmp.c_str(),path.c_str()),"File changed or location is read-only. Save a copy.");
    }catch(...){unlink(tmp.c_str());close(fd);throw;}
    close(fd);
}
int main(int argc,char** argv)try{
    rlimit memory{512ul<<20,512ul<<20},cpu{8,8},core{0,0};
    setrlimit(RLIMIT_AS,&memory);setrlimit(RLIMIT_CPU,&cpu);setrlimit(RLIMIT_CORE,&core);umask(077);
    check(argc==3,"Expected a file.");string action=argv[1],path=argv[2];struct stat info{};
    if(action=="read"){cout<<decode(readFile(path,info)).dump();return 0;}
    check(action=="save","Invalid command.");
    J doc;cin>>doc;auto& rows=doc.at("rows");bool bin=doc.at("binary");size_t pos=0;
    check(rows.is_array() && rows.size()<=50000 && !rows.empty(),"Invalid or empty document.");
    auto tree=makeNode(rows,pos,0,bin);
    check(pos==rows.size(),"Invalid hierarchy.");
    char* data=nullptr;uint32_t n=0;
    auto error=bin?plist_to_bin(tree.get(),&data,&n):plist_to_xml(tree.get(),&data,&n);
    check(!error && data && n<=limit,"Cannot encode this document in the chosen format or it exceeds 8 MB.");
    string bytes(data,n);plist_mem_free(data);
    auto parsed=decode(bytes);J canonical=J::array();flatten(tree.get(),canonical,0,"Root");
    check(parsed["rows"]==canonical,"The new document would lose data. Save in a different format.");
    publish(path,bytes,doc.at("digest"));cout<<parsed.dump();
}catch(const J::exception&){cout<<"Invalid document structure.";return 1;}
catch(const exception& e){cout<<e.what();return 1;}
