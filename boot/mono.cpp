// Build an OFL console strike for the VM. Keep the 256-glyph limit for bright colors.
#include <ft2build.h>
#include FT_FREETYPE_H
#include <cstdint>
#include <cstdio>
#include <array>
#include <string>
int main(){
    FT_Library lib;
    FT_Face face;
    if(FT_Init_FreeType(&lib) || FT_New_Face(lib,"/usr/share/fonts/TTF/JetBrainsMono-Medium.ttf",0,&face) ||
       FT_Set_Pixel_Sizes(face,0,20))return 1;
    constexpr int w=12,h=26;
    uint32_t header[]={0x864ab572,0,32,1,256,2*h,h,w};
    if(fwrite(header,1,sizeof header,stdout)!=sizeof header)return 1;
    std::u32string code;
    for(int n=0;n<256;++n)code+=n;
    std::u32string extra=U"←↑→↓↵↳•…✓×─│┌┐└┘├┤┬┴┼█░▒▓▏▎▍▌▋▊▉";
    code.replace(128,extra.size(),extra);
    if(code.size()!=256)return 1;
    std::string table;
    for(char32_t ch:code){
        std::array<uint8_t,2*h> cell{};
        if(ch>=32 && ch!=127 && FT_Get_Char_Index(face,ch)){
            if(FT_Load_Char(face,ch,FT_LOAD_RENDER|FT_LOAD_TARGET_MONO))return 1;
            auto g=face->glyph;
            auto &b=g->bitmap;
            for(unsigned y=0;y<b.rows;y++)for(unsigned x=0;x<b.width;x++){
                int i=int(x)+g->bitmap_left,j=int(y)+20-g->bitmap_top;
                if(i>=0 && i<w && j>=0 && j<h && (b.buffer[y*b.pitch+x/8]&(128>>(x%8))))
                    cell[2*j+i/8]|=128>>(i%8);
            }
        }
        if(fwrite(cell.data(),1,cell.size(),stdout)!=cell.size())return 1;
        if(ch<128)table+=char(ch);
        else {
            if(ch>2047){table+=char(224|(ch>>12));table+=char(128|((ch>>6)&63));}
            else table+=char(192|(ch>>6));
            table+=char(128|(ch&63));
        }
        table+=char(255);
    }
    return fwrite(table.data(),1,table.size(),stdout)!=table.size();
}
