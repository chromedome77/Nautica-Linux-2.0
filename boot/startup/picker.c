// Nautica workstation EFI application. All paths are on the ESP that supplied this image.
#include <Uefi.h>
#include <Protocol/LoadedImage.h>
#include <Protocol/SimpleFileSystem.h>
#include <Protocol/GraphicsOutput.h>
#include <Protocol/SimplePointer.h>
#include <Protocol/AbsolutePointer.h>
#include <Protocol/UsbIo.h>
#include <Protocol/SimpleTextInEx.h>
#define KIT L"\\nautica-startup-1.4.2\\"
static struct Entry {CHAR16 *kernel,*options,*title;} entries[]={
    {L"\\vmlinuz-linux",L"\\loader\\entries\\arch.conf",L"Nautica OS (Arch Linux)"},
    {KIT L"linux",KIT L"startup.cfg",L"Hardware tools (Del)"},
    {KIT L"linux-lts",KIT L"desk.cfg",L"Recovery Desk (LTS)"},
    {KIT L"linux-lts",KIT L"console.cfg",L"Recovery console (LTS)"},
    {L"\\vmlinuz-linux",L"\\loader\\entries\\arch-safe.conf",L"Arch Linux (safe mode)"},
    {L"\\vmlinuz-linux-lts",L"\\loader\\entries\\arch-lts.conf",L"Linux LTS"},
    {NULL,NULL,L"Options"},
    {L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi",NULL,L"Windows"}
};
static EFI_GUID loaded=EFI_LOADED_IMAGE_PROTOCOL_GUID,device=EFI_DEVICE_PATH_PROTOCOL_GUID,
    fs=EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID,video=EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID,
    relative=EFI_SIMPLE_POINTER_PROTOCOL_GUID,absolute=EFI_ABSOLUTE_POINTER_PROTOCOL_GUID;
static EFI_SYSTEM_TABLE *st;
static EFI_BOOT_SERVICES *bs;
static EFI_HANDLE parent,disk;
static CHAR16 options[2049];
static CHAR8 buffer[4097];
static VOID *protocol(EFI_HANDLE h, EFI_GUID *id){
    VOID *p=NULL;
    if(EFI_ERROR(bs->HandleProtocol(h,id,&p)))return NULL;
    return p;
}
static EFI_STATUS open_file(CHAR16 *name,EFI_FILE_PROTOCOL **file){
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *volume=protocol(disk,&fs);
    if(!volume)return EFI_NO_MEDIA;
    EFI_FILE_PROTOCOL *root;
    EFI_STATUS rc=volume->OpenVolume(volume,&root);
    if(EFI_ERROR(rc))return rc;
    rc=root->Open(root,file,name,EFI_FILE_MODE_READ,0);
    root->Close(root);
    return rc;
}
// Only offer an x64 EFI application at the conventional path on this ESP.
// This is a presence check. Firmware LoadImage enforces its own policy at launch.
static BOOLEAN windows_loader(void){
    EFI_FILE_PROTOCOL *file;
    if(EFI_ERROR(open_file(entries[7].kernel,&file)))return FALSE;
    UINT8 header[96];
    UINTN size=64;
    BOOLEAN valid=FALSE;
    if(!EFI_ERROR(file->Read(file,&size,header)) && size==64 && header[0]=='M' && header[1]=='Z'){
        UINT32 offset;
        bs->CopyMem(&offset,header+60,4);
        size=sizeof header;
        valid=offset>=64 && !EFI_ERROR(file->SetPosition(file,offset)) &&
            !EFI_ERROR(file->Read(file,&size,header)) && size==sizeof header &&
            header[0]=='P' && header[1]=='E' && !header[2] && !header[3] && header[4]==0x64 && header[5]==0x86 &&
            header[24]==0x0b && header[25]==2 && header[92]==10 && !header[93];
    }
    file->Close(file);
    return valid;
}
// Only the three fixed Arch entries are accepted. Use exactly the same limits
// in the installer so it cannot promote a menu that rejects the current files.
static BOOLEAN equal(const char *a,const char *b){
    while(*a && *a==*b){a++;b++;}
    return *a==*b;
}
static BOOLEAN begins(const char *s,const char *prefix){
    while(*prefix)if(*s++!=*prefix++)return FALSE;
    return TRUE;
}
static BOOLEAN wordchar(char c){
    if((c>='a' && c<='z') || (c>='A' && c<='Z') || (c>='0' && c<='9'))return TRUE;
    for(const char *p="_.,=:/+@%-";*p;p++)if(*p==c)return TRUE;
    return FALSE;
}
static BOOLEAN arch_options(UINTN bytes,BOOLEAN lts){
    char *p=(char*)buffer,*fields[4]={0};
    const char *keys[]={"title","linux","initrd","options"};
    for(UINTN i=0;i<bytes;i++){
        if(p[i]=='\t')p[i]=' ';
        else if(p[i]=='\r'){if(i+1>=bytes || p[i+1]!='\n')return FALSE;p[i]=' ';}
        else if(p[i]!='\n' && (p[i]<' ' || p[i]>'~'))return FALSE;
    }
    p[bytes]=0;
    while(*p){
        char *line=p;
        while(*p && *p!='\n')p++;
        char *end=p;
        if(*p)*p++=0;
        while(end>line && end[-1]==' ')*--end=0;
        while(*line==' ')line++;
        if(!*line || *line=='#')continue;
        char *value=line;
        while(*value && *value!=' ')value++;
        if(!*value)return FALSE;
        *value++=0;
        while(*value==' ')value++;
        int i=0;
        while(i<4 && !equal(line,keys[i]))i++;
        if(i==4 || fields[i])return FALSE;
        fields[i]=value;
    }
    if(!fields[1] || !fields[2] || !fields[3] ||
       !equal(fields[1],lts?"/vmlinuz-linux-lts":"/vmlinuz-linux") ||
       !equal(fields[2],lts?"/initramfs-linux-lts.img":"/initramfs-linux.img"))return FALSE;
    const char *init=lts?"initrd=\\initramfs-linux-lts.img":"initrd=\\initramfs-linux.img";
    int n=0,roots=0;
    while(*init)options[n++]=*init++;
    p=fields[3];
    while(*p){
        if(begins(p,"initrd=") || n>=2048)return FALSE;
        if(begins(p,"root=")){
            if(!p[5] || p[5]==' ')return FALSE;
            roots++;
        }
        options[n++]=' ';
        while(*p && *p!=' '){
            if(n>=2048 || !wordchar(*p))return FALSE;
            options[n++]=*p++;
        }
        while(*p==' ')p++;
    }
    options[n]=0;
    return roots==1;
}
static EFI_STATUS read_options(CHAR16 *name,int index){
    EFI_FILE_PROTOCOL *file;
    EFI_STATUS rc=open_file(name,&file);
    if(EFI_ERROR(rc))return rc;
    UINTN bytes=sizeof buffer;
    rc=file->Read(file,&bytes,buffer);
    file->Close(file);
    if(EFI_ERROR(rc))return rc;
    if(!bytes || bytes>=sizeof buffer)return EFI_INVALID_PARAMETER;
    if(index==0 || index==4 || index==5)return arch_options(bytes,index==5)?EFI_SUCCESS:EFI_INVALID_PARAMETER;
    if(bytes>2048)return EFI_INVALID_PARAMETER;
    for(UINTN i=0;i<bytes;i++){
        if(buffer[i]<' ' || buffer[i]>'~')return EFI_INVALID_PARAMETER;
        options[i]=buffer[i];
    }
    options[bytes]=0;
    return EFI_SUCCESS;
}
static UINTN length(CHAR16 *s){UINTN n=0;while(s[n])n++;return (n+1)*2;}
enum {PAUSED,BOOT1,BOOT2,USB1,USB2,USB3,CONFIG_ERROR,LOAD_ERROR,RETURNED};
static CHAR16 *status[]={L"Press Enter to continue",L"Starting Nautica OS in 1 second",L"Starting Nautica OS in 2 seconds",
    L"Checking keyboard (1 s)",L"Checking keyboard (2 s)",L"Checking keyboard (3 s)",
    L"Could not read startup settings",L"Could not load the startup file",L"The startup program returned"};
static int w,h,ox,oy,sel,state,x=960,y=540,pressed=-1;
static BOOLEAN visible,advanced,windows;
static EFI_STATUS error;
static EFI_EVENT clicks;
enum {OPTIONS=6,WINDOWS=7,GO=8,BACK=9,TOP=352,STEP=320};
static int count(void){return advanced?5:windows?3:2;}
static int entry(int i){return advanced?i+1:i==0?0:i==count()-1?OPTIONS:WINDOWS;}
static int center(int i){return 960+(2*i-count()+1)*STEP/2;}
static EFI_STATUS start(int index){
    struct Entry e=entries[index];
    if(e.options){
        state=CONFIG_ERROR;
        EFI_STATUS rc=read_options(e.options,index);
        if(EFI_ERROR(rc))return rc;
        e.options=options;
    }
    state=LOAD_ERROR;
    UINT8 *prefix=protocol(disk,&device);
    if(!prefix)return EFI_NO_MEDIA;
    UINTN n=0;
    while(n<4096 && prefix[n]!=END_DEVICE_PATH_TYPE){
        UINTN len=prefix[n+2]+256*prefix[n+3];
        if(len<4)return EFI_DEVICE_ERROR;
        n+=len;
    }
    if(n>=4096 || prefix[n+1]!=END_ENTIRE_DEVICE_PATH_SUBTYPE)return EFI_DEVICE_ERROR;
    UINTN file=length(e.kernel)+4;
    UINT8 *path;
    if(EFI_ERROR(bs->AllocatePool(EfiLoaderData,n+file+4,(VOID**)&path)))return EFI_OUT_OF_RESOURCES;
    bs->CopyMem(path,prefix,n);
    path[n]=MEDIA_DEVICE_PATH;path[n+1]=MEDIA_FILEPATH_DP;path[n+2]=file;path[n+3]=file>>8;
    bs->CopyMem(path+n+4,e.kernel,file-4);
    bs->CopyMem(path+n+file,prefix+n,4);
    EFI_HANDLE child=NULL;
    EFI_STATUS rc=bs->LoadImage(FALSE,parent,(EFI_DEVICE_PATH_PROTOCOL*)path,NULL,0,&child);
    bs->FreePool(path);
    if(EFI_ERROR(rc)){if(child)bs->UnloadImage(child);return rc;}
    EFI_LOADED_IMAGE_PROTOCOL *image=protocol(child,&loaded);
    if(!image){bs->UnloadImage(child);return EFI_DEVICE_ERROR;}
    if(e.options){
        image->LoadOptions=e.options;
        image->LoadOptionsSize=length(e.options);
    }
    state=RETURNED;
    return bs->StartImage(child,NULL,NULL);
}

extern const UINT32 art[];
static EFI_GRAPHICS_OUTPUT_PROTOCOL *gop;
static UINT32 *back;
static int clamp(int v,int lo,int hi){return v<lo?lo:v>hi?hi:v;}
static void graphics(void){
    gop=protocol(st->ConsoleOutHandle,&video);
    if(!gop && EFI_ERROR(bs->LocateProtocol(&video,NULL,(VOID**)&gop)))return;
    int best=0;
    UINT32 mode=gop->Mode->Mode;
    for(UINT32 i=0;i<gop->Mode->MaxMode;i++){
        EFI_GRAPHICS_OUTPUT_MODE_INFORMATION *info;
        UINTN size;
        if(EFI_ERROR(gop->QueryMode(gop,i,&size,&info)))continue;
        UINT32 a=info->HorizontalResolution,b=info->VerticalResolution;
        int rank=(a==2560&&b==1440)?3:(a==1920&&b==1080)?2:(a==1280&&b==720)?1:0;
        if(rank>best){best=rank;mode=i;}
        bs->FreePool(info);
    }
    if(mode!=gop->Mode->Mode)gop->SetMode(gop,mode);
    int a=gop->Mode->Info->HorizontalResolution,b=gop->Mode->Info->VerticalResolution;
    if(a<640 || b<400 || a>8192 || b>8192)return;
    int unit=clamp(a/16,1,clamp(b/9,1,240));
    w=16*unit;h=9*unit;ox=(a-w)/2;oy=(b-h)/2;
    if(EFI_ERROR(bs->AllocatePool(EfiLoaderData,(UINTN)w*h*4,(VOID**)&back))){back=NULL;return;}
    EFI_GRAPHICS_OUTPUT_BLT_PIXEL white={255,255,255,0};
    gop->Blt(gop,&white,EfiBltVideoFill,0,0,0,0,a,b,0);
}
static void blit(int l,int t,int width,int height){
    if(EFI_ERROR(gop->Blt(gop,(EFI_GRAPHICS_OUTPUT_BLT_PIXEL*)back,EfiBltBufferToVideo,
                         l,t,l+ox,t+oy,width,height,w*4))){
        bs->FreePool(back);back=NULL;
    }
}
enum {TILE=288*360,LABELS=8*2*TILE,HEX=LABELS+(RETURNED+1)*1000*52,
      HELP=HEX+16*20*32,PREV=HELP+1200*52,cursor=PREV+248*64};
static void pointer(void){
    int l=x*w/1920,t=y*h/1080;
    int width=clamp(27*w/1920,1,w-l),height=clamp(38*h/1080,1,h-t);
    static UINT32 saved[54*76];
    for(int j=0;j<height;j++)for(int i=0;i<width;i++){
        int k=(t+j)*w+l+i;
        saved[j*width+i]=back[k];
        UINT32 p=art[cursor+j*1080/h*27+i*1920/w];
        if(p>>31)back[k]=p;
    }
    blit(l,t,width,height);
    if(back)for(int j=0;j<height;j++)bs->CopyMem(back+(t+j)*w+l,saved+j*width,width*4);
}
static void paint(int left,int top,int width,int height,int offset){
    int right=(left+width)*w/1920,bottom=(top+height)*h/1080;
    int x0=left*w/1920,y0=top*h/1080;
    for(int j=y0;j<bottom;j++){
        int line=offset+(j-y0)*height/(bottom-y0)*width;
        for(int i=x0;i<right;i++)back[j*w+i]=art[line+(i-x0)*width/(right-x0)];
    }
}
static void draw(void){
    CHAR16 code[17]={0};
    if(state>=CONFIG_ERROR)for(int i=0;i<16;i++)code[i]=L"0123456789ABCDEF"[(error>>(60-i*4))&15];
    if(back){
        bs->SetMem(back,(UINTN)w*h*4,255);
        for(int i=0;i<count();i++)paint(center(i)-144,TOP,288,360,(2*entry(i)+(sel==i))*TILE);
        paint(460,748,1000,52,LABELS+state*1000*52);
        if(state>=CONFIG_ERROR)for(int i=0;i<16;i++)
            paint(800+i*20,808,20,32,HEX+((error>>(60-i*4))&15)*20*32);
        if(advanced)paint(836,940,248,64,PREV);
        else paint(360,946,1200,52,HELP);
        blit(0,0,w,h);
        if(back && visible)pointer();
        if(back)return;
    }
    EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL *out=st->ConOut;
    out->ClearScreen(out);
    out->OutputString(out,L"Nautica OS   Arrows / Enter   Space pauses   Esc goes back   Del opens tools\r\n\r\n");
    for(int i=0;i<count();i++){
        out->OutputString(out,i==sel?L"  > ":L"    ");
        out->OutputString(out,entries[entry(i)].title);
        out->OutputString(out,L"\r\n");
    }
    out->OutputString(out,status[state]);
    if(state>=CONFIG_ERROR){out->OutputString(out,L"   EFI ");out->OutputString(out,code);}
}
static int hit(void){
    if(advanced && x>=836 && x<1084 && y>=940 && y<1004)return BACK;
    int dx=x-center(sel),dy=y-TOP-322;
    if(dx*dx+dy*dy<=32*32)return GO;
    for(int i=0;i<count();i++)if(x>=center(i)-137 && x<center(i)+137 && y>=TOP && y<TOP+278)return i;
    return -1;
}
static int last=-1;
static int move(int nx,int ny,BOOLEAN down,BOOLEAN *was,BOOLEAN tablet){
    static BOOLEAN initialized;
    static int originX=960,originY=540;
    if(!back)return -1;
    nx=clamp(nx,0,1919);ny=clamp(ny,0,1079);
    if(tablet && !initialized){
        initialized=TRUE;
        if(!visible && !down){originX=x=nx;originY=y=ny;return -1;}
    }
    if(nx==x && ny==y && down==*was)return -1;
    if(visible){
        int l=x*w/1920,t=y*h/1080;
        blit(l,t,clamp(54,1,w-l),clamp(76,1,h-t));
    }
    x=nx;y=ny;
    int dx=x-originX,dy=y-originY;
    if(!visible && !down && dx*dx+dy*dy<100)return -1;
    visible=TRUE;
    int before=state,old=sel,button=hit(),choice=-1;
    if(state<CONFIG_ERROR)state=PAUSED;
    if(down && !*was)pressed=button;
    BOOLEAN arm=FALSE;
    if(!down && *was){
        if(pressed==button && button>=0){
            if(button==BACK)choice=BACK;
            else if(button==GO || (button==last && button==sel && clicks && bs->CheckEvent(clicks)==EFI_NOT_READY))choice=entry(sel);
            else{
                sel=button;
                state=PAUSED;
                arm=TRUE;
            }
        }else last=-1;
        pressed=-1;
    }
    *was=down;
    if(old!=sel || before!=state)draw();
    else if(back)pointer();
    if(arm && clicks){
        // Rearming does not clear a previous, unconsumed expiration on OVMF.
        bs->SetTimer(clicks,TimerCancel,0);
        bs->CheckEvent(clicks);
        last=EFI_ERROR(bs->SetTimer(clicks,TimerRelative,5000000))?-1:button;
    }
    return choice;
}
static int coord(UINT64 value,UINT64 min,UINT64 max,int extent){
    if(value<min || max<=min || value>max || max-min>0xffffffff)return 0;
    return (int)((value-min)*extent/(max-min));
}
extern UINT8 driver[],driverEnd[];
static void connect_mice(void){
    EFI_HANDLE helper[2]={NULL,NULL};
    BOOLEAN tried=FALSE;
    EFI_GUID usb=EFI_USB_IO_PROTOCOL_GUID;
    EFI_HANDLE *handles;
    UINTN count;
    if(EFI_ERROR(bs->LocateHandleBuffer(ByProtocol,&usb,NULL,&count,&handles)))return;
    for(UINTN i=0;i<count;i++){
        EFI_USB_IO_PROTOCOL *io=protocol(handles[i],&usb);
        EFI_USB_INTERFACE_DESCRIPTOR d;
        if(io && !EFI_ERROR(io->UsbGetInterfaceDescriptor(io,&d)) &&
           d.InterfaceClass==3 && d.InterfaceSubClass==1 && d.InterfaceProtocol==2 &&
           !protocol(handles[i],&relative) && !protocol(handles[i],&absolute)){
            bs->ConnectController(handles[i],NULL,NULL,FALSE);
            if(protocol(handles[i],&relative) || protocol(handles[i],&absolute))continue;
            // Firmware may enumerate a boot mouse yet provide no driver. Never disconnect an existing one.
            if(!tried){
                tried=TRUE;
                EFI_HANDLE image=NULL;
                if(!EFI_ERROR(bs->LoadImage(FALSE,parent,NULL,driver,(UINTN)driverEnd-(UINTN)driver,&image)) &&
                   !EFI_ERROR(bs->StartImage(image,NULL,NULL)))helper[0]=image;
            }
            if(helper[0])bs->ConnectController(handles[i],helper,NULL,FALSE);
        }
    }
    bs->FreePool(handles);
}
static EFI_GUID simple=EFI_SIMPLE_TEXT_INPUT_PROTOCOL_GUID,extended=EFI_SIMPLE_TEXT_INPUT_EX_PROTOCOL_GUID;
static EFI_HANDLE keyboards[8];
static UINTN keyboard_count;

// A console splitter may exist even with every external port offline. Only a
// USB boot keyboard with a text input protocol ends the extra wait early.
static BOOLEAN scan_keyboards(void){
    EFI_GUID usb=EFI_USB_IO_PROTOCOL_GUID;
    EFI_HANDLE *handles;
    UINTN count;
    keyboard_count=0;
    if(EFI_ERROR(bs->LocateHandleBuffer(ByProtocol,&usb,NULL,&count,&handles)))return FALSE;
    for(UINTN i=0;i<count && keyboard_count<sizeof keyboards/sizeof *keyboards;i++){
        EFI_HANDLE h=handles[i];
        EFI_USB_IO_PROTOCOL *io=protocol(h,&usb);
        EFI_USB_INTERFACE_DESCRIPTOR d;
        if(!io || EFI_ERROR(io->UsbGetInterfaceDescriptor(io,&d)) ||
           d.InterfaceClass!=3 || d.InterfaceSubClass!=1 || d.InterfaceProtocol!=1)continue;
        if(!protocol(h,&simple) && !protocol(h,&extended))bs->ConnectController(h,NULL,NULL,FALSE);
        if(protocol(h,&simple) || protocol(h,&extended))keyboards[keyboard_count++]=h;
    }
    bs->FreePool(handles);
    return keyboard_count!=0;
}
static BOOLEAN read_key(EFI_INPUT_KEY *key){
    for(UINTN i=0;i<=keyboard_count;i++){
        EFI_HANDLE h=i?keyboards[i-1]:st->ConsoleInHandle;
        if(i && h==st->ConsoleInHandle)continue;
        EFI_SIMPLE_TEXT_INPUT_PROTOCOL *in=i?protocol(h,&simple):st->ConIn;
        if(in){
            if(in->WaitForKey)bs->CheckEvent(in->WaitForKey);
            if(!EFI_ERROR(in->ReadKeyStroke(in,key)) && (key->ScanCode || key->UnicodeChar))return TRUE;
        }
        EFI_SIMPLE_TEXT_INPUT_EX_PROTOCOL *ex=h?protocol(h,&extended):NULL;
        EFI_KEY_DATA data={0};
        if(ex && !EFI_ERROR(ex->ReadKeyStrokeEx(ex,&data)) && (data.Key.ScanCode || data.Key.UnicodeChar)){
            *key=data.Key;
            return TRUE;
        }
    }
    return FALSE;
}
static int poll_mouse(void){
    static BOOLEAN down,touch;
    if(!back)return -1;
    for(int kind=0;kind<2;kind++){
        EFI_GUID *id=kind?&absolute:&relative;
        EFI_HANDLE handles[32];
        UINTN size=sizeof handles;
        if(EFI_ERROR(bs->LocateHandle(ByProtocol,id,NULL,&size,handles)))continue;
        // Read physical devices before aggregators that may round small motions to zero.
        for(UINTN i=0;i<=size/sizeof(EFI_HANDLE);i++){
            EFI_HANDLE handle=st->ConsoleInHandle;
            if(i<size/sizeof(EFI_HANDLE)){
                if(handles[i]==handle)continue;
                handle=handles[i];
            }
            if(!kind){
                EFI_SIMPLE_POINTER_PROTOCOL *mouse=protocol(handle,id);
                EFI_SIMPLE_POINTER_STATE m;
                if(mouse && !EFI_ERROR(mouse->GetState(mouse,&m)) && (m.RelativeMovementX || m.RelativeMovementY || down!=m.LeftButton))
                    return move(x+clamp(m.RelativeMovementX,-1920,1920),y+clamp(m.RelativeMovementY,-1080,1080),m.LeftButton,&down,FALSE);
            }else{
                EFI_ABSOLUTE_POINTER_PROTOCOL *pad=protocol(handle,id);
                EFI_ABSOLUTE_POINTER_STATE a;
                if(!pad || !pad->Mode || EFI_ERROR(pad->GetState(pad,&a)))continue;
                EFI_ABSOLUTE_POINTER_MODE *p=pad->Mode;
                if(p->AbsoluteMaxX<=p->AbsoluteMinX || p->AbsoluteMaxY<=p->AbsoluteMinY)continue;
                int u=coord(a.CurrentX,p->AbsoluteMinX,p->AbsoluteMaxX,w+2*ox-1);
                int v=coord(a.CurrentY,p->AbsoluteMinY,p->AbsoluteMaxY,h+2*oy-1);
                return move((u-ox)*1920/w,(v-oy)*1080/h,a.ActiveButtons&1,&touch,TRUE);
            }
        }
    }
    return -1;
}
EFI_STATUS EFIAPI efi_main(EFI_HANDLE handle,EFI_SYSTEM_TABLE *system){
    st=system;bs=st->BootServices;parent=handle;
    EFI_LOADED_IMAGE_PROTOCOL *self=protocol(handle,&loaded);
    if(!self || !self->DeviceHandle)return EFI_NOT_FOUND;
    disk=self->DeviceHandle;
    bs->SetWatchdogTimer(0,0,0,NULL);
    st->ConOut->EnableCursor(st->ConOut,FALSE);
    connect_mice();graphics();
    windows=windows_loader();
    state=scan_keyboards()?BOOT2:USB3;
    draw();
    EFI_EVENT timer=NULL;
    if(EFI_ERROR(bs->CreateEvent(EVT_TIMER,TPL_APPLICATION,NULL,NULL,&clicks)))clicks=NULL;
    if(EFI_ERROR(bs->CreateEvent(EVT_TIMER,TPL_APPLICATION,NULL,NULL,&timer)) ||
       EFI_ERROR(bs->SetTimer(timer,TimerPeriodic,10000000))){state=PAUSED;draw();}
    for(;;){
        EFI_INPUT_KEY k={0};
        int choice=-1;
        if(read_key(&k)){
            pressed=last=-1;
            if(k.ScanCode==SCAN_DELETE || k.UnicodeChar==127)choice=1;
            else if(k.UnicodeChar=='\r')choice=entry(sel);
            else if(k.ScanCode==SCAN_ESC)choice=BACK;
            else {
                if(k.ScanCode==SCAN_UP || k.ScanCode==SCAN_LEFT)sel=(sel+count()-1)%count();
                if(k.ScanCode==SCAN_DOWN || k.ScanCode==SCAN_RIGHT)sel=(sel+1)%count();
                state=PAUSED;draw();
            }
        }else choice=poll_mouse();
        if(choice<0 && state>PAUSED && state<=USB3 && !EFI_ERROR(bs->CheckEvent(timer))){
            if(state>=USB1 && (scan_keyboards() || state==USB1))state=BOOT2;
            else state--;
            if(state==PAUSED)choice=0;
            else draw();
        }
        if(choice>=0){
            pressed=last=-1;
            if(choice==OPTIONS || choice==BACK){
                BOOLEAN returning=advanced;
                advanced=choice==OPTIONS;
                sel=returning?count()-1:0;
                state=PAUSED;
            }else{
                advanced=choice>=1 && choice<=5;
                sel=advanced?choice-1:choice==WINDOWS?1:0;
                error=start(choice);
                if(back){bs->FreePool(back);back=NULL;}
                graphics();
            }
            draw();
        }
        bs->Stall(5000);
    }
}
