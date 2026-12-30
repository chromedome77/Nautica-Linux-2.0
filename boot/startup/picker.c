// Nautica workstation EFI application. All paths are on the ESP that supplied this image.
#include <Uefi.h>
#include <Protocol/LoadedImage.h>
#include <Protocol/SimpleFileSystem.h>
#include <Protocol/GraphicsOutput.h>
#include <Protocol/SimplePointer.h>
#include <Protocol/AbsolutePointer.h>
#include <Protocol/UsbIo.h>
#include <Protocol/SimpleTextInEx.h>
#define KIT L"\\nautica-startup-1.2.1\\"
#define RECOVERY L" console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode="
#define RAM L"initrd=" KIT L"recovery-initrd" RECOVERY L"desk"
static struct Entry {CHAR16 *kernel,*options,*title;} entries[]={
    {L"\\vmlinuz-linux",KIT L"arch.conf.cfg",L"Arch Linux"},
    {KIT L"linux",L"initrd=" KIT L"initrd" RECOVERY L"startup",L"Hardware tools (Del)"},
    {KIT L"linux-lts",RAM,L"Recovery Desk (LTS)"},
    {KIT L"linux-lts",RAM L" nautica.boot=plain",L"Recovery console (LTS)"},
    {L"\\vmlinuz-linux",KIT L"arch-safe.conf.cfg",L"Arch Linux (safe mode)"},
    {L"\\vmlinuz-linux-lts",KIT L"arch-lts.conf.cfg",L"Arch Linux (LTS)"}
};
static EFI_GUID loaded=EFI_LOADED_IMAGE_PROTOCOL_GUID,device=EFI_DEVICE_PATH_PROTOCOL_GUID,
    fs=EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID,video=EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID,
    relative=EFI_SIMPLE_POINTER_PROTOCOL_GUID,absolute=EFI_ABSOLUTE_POINTER_PROTOCOL_GUID;
static EFI_SYSTEM_TABLE *st;
static EFI_BOOT_SERVICES *bs;
static EFI_HANDLE parent,disk;
static CHAR16 options[2049];
static CHAR8 buffer[2049];
static VOID *protocol(EFI_HANDLE h, EFI_GUID *id){
    VOID *p=NULL;
    if(EFI_ERROR(bs->HandleProtocol(h,id,&p)))return NULL;
    return p;
}
static BOOLEAN read_options(CHAR16 *name){
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *volume=protocol(disk,&fs);
    EFI_FILE_PROTOCOL *root,*file;
    if(!volume || EFI_ERROR(volume->OpenVolume(volume,&root)))return FALSE;
    EFI_STATUS status=root->Open(root,&file,name,EFI_FILE_MODE_READ,0);
    root->Close(root);
    if(EFI_ERROR(status))return FALSE;
    UINTN bytes=sizeof buffer;
    status=file->Read(file,&bytes,buffer);
    file->Close(file);
    if(EFI_ERROR(status) || !bytes || bytes>=sizeof buffer)return FALSE;
    for(UINTN i=0;i<bytes;i++){
        if(buffer[i]<' ' || buffer[i]>'~')return FALSE;
        options[i]=buffer[i];
    }
    options[bytes]=0;
    return TRUE;
}
static UINTN length(CHAR16 *s){UINTN n=0;while(s[n])n++;return (n+1)*2;}
static EFI_STATUS start(int index){
    struct Entry e=entries[index];
    if(e.options[0]=='\\'){
        if(!read_options(e.options))return EFI_NOT_FOUND;
        e.options=options;
    }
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
    image->LoadOptions=e.options;
    image->LoadOptionsSize=length(e.options);
    return bs->StartImage(child,NULL,NULL);
}

extern const UINT32 art[];
static EFI_GRAPHICS_OUTPUT_PROTOCOL *gop;
static UINT32 *back;
enum {PAUSED,BOOT1,BOOT2,FAILED,USB1,USB2,USB3};
static CHAR16 *status[]={L"Paused",L"Boot in 1 s",L"Boot in 2 s",L"Boot failed. Choose another entry.",
    L"Checking keyboard (1 s)",L"Checking keyboard (2 s)",L"Checking keyboard (3 s)"};
static int w,h,ox,oy,sel,state,x=812,y=550,pressed=-1;
static BOOLEAN visible;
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
    EFI_GRAPHICS_OUTPUT_BLT_PIXEL black={0,0,0,0};
    gop->Blt(gop,&black,EfiBltVideoFill,0,0,0,0,a,b,0);
}
static void blit(int l,int t,int width,int height){
    if(EFI_ERROR(gop->Blt(gop,(EFI_GRAPHICS_OUTPUT_BLT_PIXEL*)back,EfiBltBufferToVideo,
                         l,t,l+ox,t+oy,width,height,w*4))){
        bs->FreePool(back);back=NULL;
    }
}
enum {base=1920*1080,labels=base+6*582*72,cursor=labels+(USB3+1)*190*52};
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
static void draw(void){
    if(back){
        for(int j=0;j<h;j++){
            int v=j*1080/h,top=326+sel*78;
            for(int i=0;i<w;i++){
                int u=i*1920/w;
                int k=v*1920+u;
                if(v>=top && v<top+72 && u>=174 && u<756)k=base+(sel*72+v-top)*582+u-174;
                if(v>=211 && v<263 && u>=550 && u<740)k=labels+(state*52+v-211)*190+u-550;
                back[j*w+i]=art[k];
            }
        }
        blit(0,0,w,h);
        if(back && visible)pointer();
        if(back)return;
    }
    EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL *out=st->ConOut;
    out->ClearScreen(out);
    out->OutputString(out,L"Nautica OS     Arrows / Enter     Space pauses     Del opens hardware tools\r\n\r\n");
    for(int i=0;i<6;i++){
        out->OutputString(out,i==sel?L"  > ":L"    ");
        out->OutputString(out,entries[i].title);
        out->OutputString(out,L"\r\n");
    }
    out->OutputString(out,status[state]);
}
static int hover(void){
    if(x<174 || x>=756 || y<326 || y>=326+6*78 || (y-326)%78>=72)return -1;
    return (y-326)/78;
}
static int move(int nx,int ny,BOOLEAN down,BOOLEAN *was){
    if(!back || (nx==x && ny==y && down==*was))return -1;
    if(visible){
        int l=x*w/1920,t=y*h/1080;
        blit(l,t,clamp(54,1,w-l),clamp(76,1,h-t));
    }
    x=clamp(nx,0,1919);y=clamp(ny,0,1079);visible=TRUE;
    int row=hover(),old=sel,before=state;
    state=PAUSED;
    if(row>=0)sel=row;
    if(down && !*was)pressed=row;
    int choice=(!down && *was && pressed==row)?row:-1;
    *was=down;
    if(old!=sel || before!=state)draw();
    else if(back)pointer();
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
                    return move(x+clamp(m.RelativeMovementX,-1920,1920),y+clamp(m.RelativeMovementY,-1080,1080),m.LeftButton,&down);
            }else{
                EFI_ABSOLUTE_POINTER_PROTOCOL *pad=protocol(handle,id);
                EFI_ABSOLUTE_POINTER_STATE a;
                if(!pad || !pad->Mode || EFI_ERROR(pad->GetState(pad,&a)))continue;
                EFI_ABSOLUTE_POINTER_MODE *p=pad->Mode;
                if(p->AbsoluteMaxX<=p->AbsoluteMinX || p->AbsoluteMaxY<=p->AbsoluteMinY)continue;
                int u=coord(a.CurrentX,p->AbsoluteMinX,p->AbsoluteMaxX,w+2*ox-1);
                int v=coord(a.CurrentY,p->AbsoluteMinY,p->AbsoluteMaxY,h+2*oy-1);
                return move((u-ox)*1920/w,(v-oy)*1080/h,a.ActiveButtons&1,&touch);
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
    state=scan_keyboards()?BOOT2:USB3;
    draw();
    EFI_EVENT timer=NULL;
    if(EFI_ERROR(bs->CreateEvent(EVT_TIMER,TPL_APPLICATION,NULL,NULL,&timer)) ||
       EFI_ERROR(bs->SetTimer(timer,TimerPeriodic,10000000))){state=PAUSED;draw();}
    for(;;){
        EFI_INPUT_KEY k={0};
        int choice=-1;
        if(read_key(&k)){
            if(k.ScanCode==SCAN_DELETE || k.UnicodeChar==127)choice=1;
            else if(k.UnicodeChar=='\r')choice=sel;
            else {
                if(k.ScanCode==SCAN_UP)sel=(sel+5)%6;
                if(k.ScanCode==SCAN_DOWN)sel=(sel+1)%6;
                if(k.ScanCode==SCAN_ESC)sel=0;
                state=PAUSED;pressed=-1;draw();
            }
        }else choice=poll_mouse();
        if(choice<0 && state!=PAUSED && state!=FAILED && !EFI_ERROR(bs->CheckEvent(timer))){
            if(state>=USB1 && (scan_keyboards() || state==USB1))state=BOOT2;
            else state--;
            if(state==PAUSED)choice=0;
            else draw();
        }
        if(choice>=0){
            start(choice);
            state=FAILED;pressed=-1;draw();
        }
        bs->Stall(5000);
    }
}
