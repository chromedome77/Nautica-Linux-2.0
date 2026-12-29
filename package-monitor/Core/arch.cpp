#include <alpm.h>
#include <libxml/parser.h>
#include <cstring>
#include <memory>
#include <string_view>

// The caller verifies the digest and OpenPGP signature before libalpm reads any package metadata.
extern "C" int inspect_archive(const char *path, const char *name, const char *version, const char *arch) {
    std::unique_ptr<alpm_handle_t,decltype(&alpm_release)> db(alpm_initialize("/", "/var/lib/pacman/", nullptr), alpm_release);
    alpm_pkg_t *raw = nullptr;
    if (!db || alpm_pkg_load(db.get(),path,0,0,&raw)) return -1;
    std::unique_ptr<alpm_pkg_t,decltype(&alpm_pkg_free)> pkg(raw,alpm_pkg_free);
    auto same = [](const char *s,const char *t) {return s && !strcmp(s,t);};
    return same(alpm_pkg_get_name(raw),name) && same(alpm_pkg_get_version(raw),version) &&
           same(alpm_pkg_get_arch(raw),arch);
}

extern "C" int headlines(const char *body, int length, char *out, size_t capacity) {
    std::unique_ptr<xmlDoc,decltype(&xmlFreeDoc)> doc(xmlReadMemory(body,length,nullptr,nullptr,
        XML_PARSE_NO_XXE|XML_PARSE_NONET|XML_PARSE_NOERROR|XML_PARSE_NOWARNING),xmlFreeDoc);
    if (!doc || doc->intSubset || doc->extSubset) return -1;
    auto root=xmlDocGetRootElement(doc.get());
    if (!root || !xmlStrEqual(root->name,BAD_CAST "rss")) return -1;
    size_t used=0;
    for (auto channel=xmlFirstElementChild(root);channel;channel=xmlNextElementSibling(channel)) {
        if (!xmlStrEqual(channel->name,BAD_CAST "channel")) continue;
        for (auto item=xmlFirstElementChild(channel);item;item=xmlNextElementSibling(item)) {
            if (!xmlStrEqual(item->name,BAD_CAST "item")) continue;
            for (auto node=xmlFirstElementChild(item);node;node=xmlNextElementSibling(node)) {
                if (!xmlStrEqual(node->name,BAD_CAST "title")) continue;
                std::unique_ptr<xmlChar,xmlFreeFunc> title(xmlNodeGetContent(node),xmlFree);
                if (!title) return -1;
                std::string_view text(reinterpret_cast<const char *>(title.get()));
                if (text.empty() || text.size()>1024 || used+text.size()+1>capacity) return -1;
                memcpy(out+used,text.data(),text.size());
                used+=text.size();
                out[used++]='\n';
                break;
            }
        }
    }
    return static_cast<int>(used);
}

#include <archive.h>
#include <archive_entry.h>
#include <cstdint>

// Only executable images and shared objects. Ignore relocatable objects, core dumps and other CPUs.
extern "C" int x86_width(const uint8_t *h){
    if(memcmp(h,"\177ELF",4) || h[5]!=1 || h[6]!=1 || h[17] || (h[16]!=2 && h[16]!=3) || h[19]) return 0;
    if(h[4]==1 && (h[18]==3 || h[18]==62)) return 32;
    return h[4]==2 && h[18]==62 ? 64 : 0;
}
// Read only fixed-size prefixes of regular members of an already authenticated package.
extern "C" bool archive_widths(const char *path, uint32_t *small, uint32_t *native){
    std::unique_ptr<archive,decltype(&archive_read_free)> a(archive_read_new(),archive_read_free);
    if(!a) return false;
    archive_read_support_filter_zstd(a.get());
    archive_read_support_filter_xz(a.get());
    archive_read_support_filter_gzip(a.get());
    archive_read_support_format_tar(a.get());
    if(archive_read_open_filename(a.get(),path,65536)!=ARCHIVE_OK) return false;
    archive_entry *e=nullptr;
    for(unsigned i=0;i<500000;i++){
        int rc=archive_read_next_header(a.get(),&e);
        if(rc==ARCHIVE_EOF) return true;
        if(rc!=ARCHIVE_OK) return false;
        uint8_t h[20];
        if(archive_entry_filetype(e)!=AE_IFREG || archive_entry_size(e)<20 || archive_entry_hardlink(e)) continue;
        if(archive_read_data(a.get(),h,sizeof h)!=sizeof h) return false;
        auto width=x86_width(h);
        *small+=width==32; *native+=width==64;
    }
    return false;
}
