#pragma once
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <lcms2.h>
#include <png.h>
#include <turbojpeg.h>

#define MAX_PROFILE_BYTES (4u * 1024 * 1024)

static void to_srgb(unsigned char *pixels, size_t count, const void *profile, size_t bytes) {
    if (!profile || !pixels || !bytes || bytes>MAX_PROFILE_BYTES) return;
    cmsHPROFILE source=cmsOpenProfileFromMem(profile,(cmsUInt32Number)bytes);
    if (!source) return;
    if (cmsGetColorSpace(source)==cmsSigRgbData) {
        cmsHPROFILE srgb=cmsCreate_sRGBProfile();
        if (srgb) {
            cmsHTRANSFORM map=cmsCreateTransform(source,TYPE_RGBA_8,srgb,TYPE_RGBA_8,
                INTENT_RELATIVE_COLORIMETRIC,cmsFLAGS_BLACKPOINTCOMPENSATION|cmsFLAGS_COPY_ALPHA);
            if (map) {
                cmsDoTransform(map,pixels,pixels,(cmsUInt32Number)count);
                cmsDeleteTransform(map);
            }
            cmsCloseProfile(srgb);
        }
    }
    cmsCloseProfile(source);
}

// A tagged PNG needs its original samples. The simplified API can apply gamma on read.
static unsigned char *tagged_png(FILE *file,int *w,int *h) {
    png_structp reader=png_create_read_struct(PNG_LIBPNG_VER_STRING,NULL,NULL,NULL);
    if (!reader) return NULL;
    png_infop info=png_create_info_struct(reader);
    unsigned char *volatile pixels=NULL;
    png_bytep *volatile rows=NULL;
    if (!info) goto end;
    if (setjmp(png_jmpbuf(reader))) {free(pixels);pixels=NULL;goto end;}
    png_init_io(reader,file);
    png_set_user_limits(reader,8192,8192);
    png_set_chunk_malloc_max(reader,MAX_PROFILE_BYTES);
    png_read_info(reader,info);
    png_charp name=NULL;
    int compression;
    png_bytep profile=NULL;
    png_uint_32 bytes=0,width=png_get_image_width(reader,info),height=png_get_image_height(reader,info);
    if ((uint64_t)width*height>24000000 ||
        !(png_get_color_type(reader,info)&PNG_COLOR_MASK_COLOR) ||
        !png_get_iCCP(reader,info,&name,&compression,&profile,&bytes) ||
        bytes<128 || bytes>MAX_PROFILE_BYTES || memcmp(profile+16,"RGB ",4)) goto end;
    png_set_expand(reader);
    if (png_get_bit_depth(reader,info)==16) png_set_strip_16(reader);
    if (!(png_get_color_type(reader,info)&PNG_COLOR_MASK_ALPHA) && !png_get_valid(reader,info,PNG_INFO_tRNS))
        png_set_add_alpha(reader,255,PNG_FILLER_AFTER);
    png_set_interlace_handling(reader);
    png_read_update_info(reader,info);
    if (png_get_rowbytes(reader,info)!=4*width) goto end;
    rows=malloc(height*sizeof(*rows));
    if (!rows) goto end;
    pixels=malloc((size_t)4*width*height);
    if (!pixels) goto end;
    for (size_t i=0;i<height;i++) rows[i]=pixels+4*i*width;
    png_read_image(reader,rows);
    to_srgb(pixels,(size_t)width*height,profile,bytes);
    *w=width;*h=height;
end:
    free(rows);
    png_destroy_read_struct(&reader,&info,NULL);
    return pixels;
}
