// SPDX-License-Identifier: BSD-2-Clause-Patent
#include <Uefi.h>
#include <PiDxe.h>
#include <Library/UefiLib.h>
#include <Library/BaseLib.h>
#include <Library/BaseMemoryLib.h>
#include <Library/PrintLib.h>
#include <Library/MemoryAllocationLib.h>
#include <Library/UefiBootServicesTableLib.h>
#include <Library/UefiRuntimeServicesTableLib.h>
#include <Library/UefiBootManagerLib.h>
#include <Library/DevicePathLib.h>
#include <Protocol/GraphicsOutput.h>
#include <Protocol/AbsolutePointer.h>
#include <Protocol/MpService.h>
#include <Protocol/Smbios.h>
#include <Protocol/Tcg2Protocol.h>
#include <Protocol/BlockIo.h>
#include <Protocol/SimpleFileSystem.h>
#include <Guid/FileSystemInfo.h>
#include <Guid/GlobalVariable.h>
#include <Guid/ImageAuthentication.h>
#include "Prefs.h"

typedef struct { INT32 Offset, X, Y, W, H, Step; } GLYPH;
#include "Inter.h"
#define WIDE 1280
#define HIGH 800
#define WHITE 0xf5f7fc
#define DIM 0xa4afc2
#define EDGE 0x303641
#define FAINT 0x788599
#define DEEP 0x10131a
#define CARD 0x191e27
#define TEAL 0x4de0b8
#define GOLD 0xffc165
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
#define FORMAT(buf,...) AsciiSPrint(buf,sizeof(buf),__VA_ARGS__)
#define CURRENT Draft.Current
#define FLAGS (EFI_VARIABLE_NON_VOLATILE|EFI_VARIABLE_BOOTSERVICE_ACCESS|EFI_VARIABLE_RUNTIME_ACCESS)

STATIC EFI_GRAPHICS_OUTPUT_PROTOCOL *Gop;
STATIC EFI_ABSOLUTE_POINTER_PROTOCOL *Mouse;
STATIC UINT32 *Pixels, Accent;
STATIC CONFIG Draft, Saved;
STATIC UINT16 Order[LIMIT], Original[LIMIT], Pos[LIMIT];
STATIC UINTN NOrder, NLoad;
STATIC INT32 Devices, Page, Focus, Selected, Popup, ExitMode, MouseX, MouseY;
STATIC EFI_BOOT_MANAGER_LOAD_OPTION *Loads;
STATIC EFI_BOOT_MANAGER_LOAD_OPTION *Boot[LIMIT];
STATIC CHAR8 Names[LIMIT][72], Cpu[56], Memory[32], Threads[40], Vendor[24], Message[136], RamTest[64], DiskTest[64];
STATIC UINT64 Capacity;
STATIC UINTN Disks, Vcpus;
STATIC UINT8 Secure, Setup;
STATIC BOOLEAN Pointing, Tpm;
STATIC EFI_TIME Now;
STATIC CHAR8 *Pages[]={"Overview","Boot","Security","Tools","Profiles","Tuning"};
STATIC UINTN Cpus[]={2,4,8}, Ram[]={3072,4096,6144,8192};
STATIC CHAR8 *Colors[]={"Crimson","Azure","Jade"};
enum { SET_DELAY=10, SET_THEME, SET_CLOCK, SET_START, ADVANCED, MEM_TEST, DISK_TEST, REFRESH, REBOOT, POWER,
       MOVE_UP, MOVE_DOWN, RUN, APPLY, CANCEL, FACTORY, HELP, BACK, CONFIRM, SET_CPU, SET_RAM, LOW, NORMAL_VM, HIGH_VM, SAVE_SLOT=40, LOAD_SLOT=44, ROW=100 };
typedef struct { INT32 X,Y,W,H,Action; } HIT;
STATIC HIT Targets[48];
STATIC INT32 NTargets, Items[24], NItems;

STATIC UINT32 Mix(UINT32 A,UINT32 B,UINT32 T) {
  UINT32 S=256-T;
  return ((((A&0xff00ff)*S+(B&0xff00ff)*T)>>8)&0xff00ff) |
         ((((A&0xff00)*S+(B&0xff00)*T)>>8)&0xff00);
}
STATIC VOID Box(INT32 X,INT32 Y,INT32 W,INT32 H,UINT32 Color) {
  INT32 R=MIN(X+W,WIDE), B=MIN(Y+H,HIGH);
  X=MAX(X,0);
  if (X>=R) return;
  for (INT32 J=MAX(Y,0);J<B;J++) SetMem32(Pixels+J*WIDE+X,(R-X)*4,Color);
}
STATIC VOID Slash(INT32 X,INT32 Y,INT32 W,INT32 H,INT32 Lean,UINT32 Color) {
  for (INT32 I=0;I<H;I++) Box(X-Lean*I/H,Y+I,W,1,Color);
}
STATIC GLYPH CONST *Glyph(INT32 Font,CHAR8 C) {
  return Glyphs+95*Font+((C<32 || C>126)?31:C-32);
}
STATIC INT32 Width(INT32 Font,CONST CHAR8 *S) {
  INT32 W=0;
  while (*S) W+=Glyph(Font,*S++)->Step;
  return W;
}
STATIC VOID Text(INT32 X,INT32 Y,INT32 Font,UINT32 Color,CONST CHAR8 *S) {
  while (*S) {
    CONST GLYPH *G=Glyph(Font,*S++);
    if (X+G->W+G->X>WIDE) break;
    for (INT32 J=0;J<G->H;J++) {
      INT32 Line=Y+J+G->Y;
      if (Line<0 || Line>=HIGH) continue;
      for (INT32 I=0;I<G->W;I++) {
        INT32 Col=X+G->X+I;
        if (Col<0) continue;
        UINT32 *P=Pixels+WIDE*Line+Col;
        UINT8 A=Masks[G->Offset+G->W*J+I];
        if (A) *P=Mix(*P,Color,A+1);
      }
    }
    X+=G->Step;
  }
}
STATIC VOID Right(INT32 X,INT32 Y,INT32 F,UINT32 Color,CONST CHAR8 *S) {
  Text(X-Width(F,S),Y,F,Color,S);
}
STATIC VOID Short(INT32 X,INT32 Y,INT32 F,UINT32 Color,CONST CHAR8 *S,INT32 W) {
  CHAR8 Buf[96];
  UINTN I=0;
  if (Width(F,S)<=W) { Text(X,Y,F,Color,S); return; }
  W-=Width(F,"...");
  while (*S && I<sizeof Buf-4 && (W-=Glyph(F,*S)->Step)>=0) Buf[I++]=*S++;
  CopyMem(Buf+I,"...",4);
  Text(X,Y,F,Color,Buf);
}
STATIC VOID Panel(INT32 X,INT32 Y,INT32 W,INT32 H,CHAR8 *Title) {
  Box(X,Y,W,H,EDGE);
  Box(X+1,Y+1,W-2,H-2,CARD);
  Box(X+1,Y+1,W-2,52,0x202631);
  Box(X+1,Y+53,W-2,1,EDGE);
  Slash(X+22,Y+19,5,17,5,Accent);
  Text(X+37,Y+34,2,WHITE,Title);
  for (INT32 J=0;J<6;J++) Slash(X+W-49+J*7,Y+17,2,19,7,0x3a4351);
}
STATIC VOID Target(INT32 X,INT32 Y,INT32 W,INT32 H,INT32 Action,BOOLEAN Navigable) {
  if (NTargets<(INT32)COUNT(Targets)) Targets[NTargets++]=(HIT){X,Y,W,H,Action};
  if (Navigable && NItems<(INT32)COUNT(Items)) Items[NItems++]=Action;
}
STATIC VOID Button(INT32 X,INT32 Y,INT32 W,INT32 Action,CHAR8 *Label,BOOLEAN Nav) {
  BOOLEAN Hot=Nav && Focus==Action;
  Box(X,Y,W,40,Hot ? Accent : 0x404957);
  Box(X+1,Y+1,W-2,38,Hot ? Mix(DEEP,Accent,64) : 0x292f3a);
  Text(X+(W-Width(1,Label))/2,Y+26,1,WHITE,Label);
  Target(X,Y,W,40,Action,Nav);
}
STATIC VOID Notice(CHAR8 *S) {
  FORMAT(Message,"%a",S);
}
STATIC UINT8 State(CHAR16 *Name) {
  UINT8 Enabled;
  UINTN N=1;
  return EFI_ERROR(gRT->GetVariable(Name,&gEfiGlobalVariableGuid,NULL,&N,&Enabled)) || N!=1 ? 2 : Enabled;
}
STATIC CHAR8 *Enrollment(CHAR16 *Name, EFI_GUID *Id) {
  UINTN Size=0;
  EFI_STATUS S=gRT->GetVariable(Name,Id,NULL,&Size,NULL);
  return S==EFI_BUFFER_TOO_SMALL ? "Enrolled" : S==EFI_NOT_FOUND ? "Empty" : "Unknown";
}
STATIC VOID ScanDisks(BOOLEAN Test) {
  EFI_HANDLE *Handles;
  UINTN N,Passed=0;
  Capacity=Disks=0;
  if (!EFI_ERROR(gBS->LocateHandleBuffer(ByProtocol,&gEfiBlockIoProtocolGuid,NULL,&N,&Handles))) {
    for (UINTN I=0;I<N;I++) {
      EFI_BLOCK_IO_PROTOCOL *B;
      if (EFI_ERROR(gBS->HandleProtocol(Handles[I],&gEfiBlockIoProtocolGuid,(VOID **)&B))) continue;
      EFI_BLOCK_IO_MEDIA *M=B->Media;
      if (M->LogicalPartition || !M->MediaPresent) continue;
      Disks++;
      Capacity+=(M->LastBlock+1)*M->BlockSize;
      if (!Test || !M->BlockSize || M->BlockSize>SIZE_1MB || M->IoAlign>SIZE_1MB) continue;
      UINTN P=EFI_SIZE_TO_PAGES(M->BlockSize);
      VOID *Data=AllocateAlignedPages(P,MAX(M->IoAlign,EFI_PAGE_SIZE));
      if (Data) {
        if (!EFI_ERROR(B->ReadBlocks(B,M->MediaId,0,M->BlockSize,Data)) &&
            !EFI_ERROR(B->ReadBlocks(B,M->MediaId,M->LastBlock,M->BlockSize,Data))) Passed++;
        FreeAlignedPages(Data,P);
      }
    }
    FreePool(Handles);
  }
  if (Test) FORMAT(DiskTest,"%u / %u drives readable",Passed,Disks);
}
STATIC VOID CheckMemory(VOID) {
  UINTN Bytes=SIZE_16MB;
  volatile UINT64 *P=AllocatePages(EFI_SIZE_TO_PAGES(Bytes));
  if (!P) { FORMAT(RamTest,"Insufficient free pages"); return; }
  BOOLEAN Ok=TRUE;
  for (UINTN J=0;J<2;J++) {
    UINT64 Mask=J ? 0x5555555555555555ULL : 0xaaaaaaaaaaaaaaaaULL;
    for (UINTN I=0;I<Bytes/8;I++) P[I]=Mask^I;
    for (UINTN I=0;I<Bytes/8;I++) if (P[I]!=(Mask^I)) Ok=FALSE;
  }
  FreePages((VOID *)P,EFI_SIZE_TO_PAGES(Bytes));
  FORMAT(RamTest,Ok?"Passed  /  16 MiB, two patterns":"Mismatch detected");
}
STATIC VOID Inventory(VOID) {
  UINT32 R[13]={0}, Top;
  AsmCpuid(0x80000000,&Top,NULL,NULL,NULL);
  if (Top>=0x80000004) for (UINT32 I=0;I<3;I++)
    AsmCpuid(0x80000002+I,R+I*4,R+I*4+1,R+I*4+2,R+I*4+3);
  CHAR8 *S=(CHAR8 *)R;
  while (*S==' ') ++S;
  FORMAT(Cpu,"%a",*S ? S : "x86-64 processor");
  AsmCpuid(0,NULL,R,R+2,R+1);
  R[3]=0;
  FORMAT(Vendor,"%a",(CHAR8 *)R);
  EFI_MP_SERVICES_PROTOCOL *Mp;
  UINTN Count;
  Vcpus=1;
  if (!EFI_ERROR(gBS->LocateProtocol(&gEfiMpServiceProtocolGuid,NULL,(VOID **)&Mp)))
    Mp->GetNumberOfProcessors(Mp,&Count,&Vcpus);
  FORMAT(Threads,"%u logical processor%a",Vcpus,Vcpus==1?"":"s");
  EFI_SMBIOS_PROTOCOL *Sm;
  EFI_SMBIOS_HANDLE Handle=SMBIOS_HANDLE_PI_RESERVED;
  EFI_SMBIOS_TYPE Type=17;
  EFI_SMBIOS_TABLE_HEADER *Record;
  UINT64 Mb=0;
  if (!EFI_ERROR(gBS->LocateProtocol(&gEfiSmbiosProtocolGuid,NULL,(VOID **)&Sm))) {
    while (!EFI_ERROR(Sm->GetNext(Sm,&Handle,&Type,&Record,NULL))) {
      SMBIOS_TABLE_TYPE17 *D=(VOID *)Record;
      if (Record->Length<14 || D->Size==0xffff) continue;
      if (D->Size==0x7fff && Record->Length>=32) Mb+=D->ExtendedSize;
      else if (D->Size<0x8000) Mb+=D->Size;
    }
  }
  if (Mb) FORMAT(Memory,"%,Lu MiB",Mb); else FORMAT(Memory,"Unknown");
  EFI_TCG2_PROTOCOL *T;
  EFI_TCG2_BOOT_SERVICE_CAPABILITY Caps={0};
  Caps.Size=sizeof Caps;
  Tpm=!EFI_ERROR(gBS->LocateProtocol(&gEfiTcg2ProtocolGuid,NULL,(VOID **)&T)) &&
      !EFI_ERROR(T->GetCapability(T,&Caps)) && Caps.TPMPresentFlag;
  Secure=State(L"SecureBoot");
  Setup=State(L"SetupMode");
  ScanDisks(FALSE);
}

STATIC EFI_STATUS ReadOrder(UINT16 *Dest,UINTN *Size) {
  *Size=sizeof Order;
  EFI_STATUS S=gRT->GetVariable(L"BootOrder",&gEfiGlobalVariableGuid,NULL,Size,Dest);
  if (EFI_ERROR(S)) return S;
  return (*Size%2)==0 ? EFI_SUCCESS : EFI_COMPROMISED_DATA;
}
STATIC VOID Identify(INT32 K,EFI_BOOT_MANAGER_LOAD_OPTION *Option) {
  CHAR8 *Name=Names[K];
  CHAR16 *D=Option->Description;
  UINTN Len=0;
  while (D && *D && Len<sizeof Names[0]-1) {
    Name[Len++]=*D>=32 && *D<=126 ? (CHAR8)*D : '?';
    D++;
  }
  Name[Len]=0;
  EFI_HANDLE *Handles;
  UINTN N,Prefix=GetDevicePathSize(Option->FilePath);
  if (Prefix<=END_DEVICE_PATH_LENGTH || EFI_ERROR(gBS->LocateHandleBuffer(ByProtocol,&gEfiSimpleFileSystemProtocolGuid,NULL,&N,&Handles))) return;
  Prefix-=END_DEVICE_PATH_LENGTH;
  for (UINTN I=0;I<N;I++) {
    EFI_DEVICE_PATH_PROTOCOL *P=DevicePathFromHandle(Handles[I]);
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *Fs;
    EFI_FILE_PROTOCOL *Root;
    if (!P || GetDevicePathSize(P)<Prefix || CompareMem(P,Option->FilePath,Prefix) ||
        EFI_ERROR(gBS->HandleProtocol(Handles[I],&gEfiSimpleFileSystemProtocolGuid,(VOID **)&Fs)) ||
        EFI_ERROR(Fs->OpenVolume(Fs,&Root))) continue;
    UINT64 Buf[80];
    UINTN Size=sizeof Buf;
    EFI_FILE_SYSTEM_INFO *Info=(VOID *)Buf;
    if (!EFI_ERROR(Root->GetInfo(Root,&gEfiFileSystemInfoGuid,&Size,Info)) &&
         Size>SIZE_OF_EFI_FILE_SYSTEM_INFO+2 && Info->VolumeLabel[0]) {
      CHAR8 Label[32]={0};
      for (UINTN J=0;J<31 && SIZE_OF_EFI_FILE_SYSTEM_INFO+2*J+2<=Size && Info->VolumeLabel[J];J++) {
        CHAR16 C=Info->VolumeLabel[J];
        Label[J]=C>=32 && C<=126 ? (CHAR8)C : '?';
      }
      FORMAT(Names[K],"%a   /   EFI volume",Label);
    }
    Root->Close(Root);
    break;
  }
  FreePool(Handles);
}
STATIC VOID LoadOrder(VOID) {
  UINTN Size;
  Loads=EfiBootManagerGetLoadOptions(&NLoad,LoadOptionTypeBoot);
  if (EFI_ERROR(ReadOrder(Order,&Size))) return;
  CopyMem(Original,Order,Size);
  NOrder=Size/2;
  for (UINTN I=0;I<NOrder;I++) {
    for (UINTN J=0;J<NLoad;J++) {
      EFI_BOOT_MANAGER_LOAD_OPTION *Opt=&Loads[J];
      if (Opt->OptionNumber==Order[I] &&
          (Opt->Attributes&(LOAD_OPTION_CATEGORY|LOAD_OPTION_ACTIVE|LOAD_OPTION_HIDDEN))==LOAD_OPTION_ACTIVE) {
        Pos[Devices]=(UINT16)I;
        Boot[Devices]=Opt;
        Identify(Devices,Opt);
        Devices++;
        break;
      }
    }
  }
}
STATIC INT32 IndexAt(INT32 Row) {
  for (INT32 I=0;I<Devices;I++) if (Boot[I]->OptionNumber==Order[Pos[Row]]) return I;
  return 0;
}
STATIC BOOLEAN Reordered(VOID) {
  return CompareMem(Order,Original,NOrder*2)!=0;
}
STATIC BOOLEAN Dirty(VOID) {
  return Reordered() || CompareMem(&Draft,&Saved,sizeof Draft)!=0;
}
STATIC EFI_STATUS WriteSettings(CONFIG *C) {
  return gRT->SetVariable(L"NauticaSetup",&SetupId,FLAGS,sizeof *C,C);
}
STATIC BOOLEAN Save(VOID) {
  BOOLEAN Prefs=CompareMem(&Draft,&Saved,sizeof Draft)!=0;
  if (Reordered()) {
    UINTN Size;
    UINT16 Temp[LIMIT];
    if (EFI_ERROR(ReadOrder(Temp,&Size)) || Size!=2*NOrder || CompareMem(Original,Temp,Size)) {
      Notice("Boot order changed outside setup. Exit and reload before saving.");
      return FALSE;
    }
  }
  EFI_STATUS S=Prefs ? WriteSettings(&Draft) : EFI_SUCCESS;
  if (!EFI_ERROR(S) && Reordered()) {
    S=gRT->SetVariable(L"BootOrder",&gEfiGlobalVariableGuid,FLAGS,NOrder*2,Order);
    if (EFI_ERROR(S) && Prefs && EFI_ERROR(WriteSettings(&Saved))) {
      Notice("Could not restore settings after a boot order error. Reopen setup.");
      return FALSE;
    }
  }
  if (EFI_ERROR(S)) FORMAT(Message,"NVRAM write failed (%r). Check variable storage.",S);
  return !EFI_ERROR(S);
}
STATIC VOID Profile(INT32 Slot,BOOLEAN Load) {
  SLOT *P=&Draft.Slots[Slot];
  if (!Load) {
    ZeroMem(P,sizeof *P);
    P->Settings=CURRENT;
    P->Used=1;
    P->N=(UINT16)Devices;
    for (INT32 I=0;I<Devices;I++) P->Order[I]=Order[Pos[I]];
    Notice("Profile captured. F10 writes it to this VM.");
  } else {
    if (!P->Used) { Notice("This slot is empty."); return; }
    CURRENT=P->Settings;
    INT32 Next=0;
    for (INT32 I=0;I<P->N;I++) {
      for (INT32 J=Next;J<Devices;J++) if (Order[Pos[J]]==P->Order[I]) {
        UINT16 Old=Order[Pos[Next]];
        Order[Pos[Next++]]=P->Order[I];
        Order[Pos[J]]=Old;
        break;
      }
    }
    Notice("Profile loaded. Only matching boot entries were restored.");
  }
}
STATIC VOID Pair(INT32 X,INT32 Y,INT32 W,CHAR8 *Label,CHAR8 *Value,UINT32 Color) {
  Text(X,Y,1,DIM,Label);
  Right(X+W,Y,1,Color,Value);
  Box(X,Y+16,W,1,EDGE);
}
STATIC CHAR8 *SecureState(VOID) {
  return Secure==1 ? "Enabled" : Secure==0 ? "Disabled" : "Unknown";
}
STATIC VOID Header(VOID) {
  CHAR8 Buf[100];
  Accent=Palette[CURRENT.Color];
  Box(0,0,WIDE,HIGH,0x0d1016);
  for (INT32 I=0;I<94;I++) Box(0,I,WIDE,1,Mix(0x232935,DEEP,I*2));
  for (INT32 I=0;I<64;I++) Slash(508+I*8,0,2,94,55,0x222833);
  Slash(864,0,3,94,55,Accent);
  Slash(872,0,6,94,55,Mix(DEEP,Accent,120));
  Slash(882,0,20,94,55,Mix(DEEP,Accent,42));
  Slash(46,24,13,45,11,Accent);
  Slash(58,24,13,45,-22,WHITE);
  Slash(91,24,13,45,11,Accent);
  Text(122,58,4,WHITE,"NAUTICA");
  Box(293,30,1,34,0x4b5260);
  Text(315,43,2,WHITE,"UEFI BIOS UTILITY");
  Text(315,65,0,DIM,"X64    /    V1.0.0    /    BUILD 01");
  if (Dirty()) {
    Box(642,38,7,7,GOLD);
    Text(659,48,0,GOLD,"Unsaved changes");
  }
  if (Now.Year) {
    CHAR8 *Months[]={"JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"};
    FORMAT(Buf,"%02u  %a  %u",Now.Day,Months[(Now.Month+11)%12],Now.Year);
    Right(1244,75,0,DIM,Buf);
    FORMAT(Buf,"%02u:%02u:%02u%a",CURRENT.Hour12 ? (Now.Hour+11)%12+1 : Now.Hour,
           Now.Minute,Now.Second,CURRENT.Hour12 ? (Now.Hour>=12 ? " PM":" AM"):"");
    Right(1244,51,4,WHITE,Buf);
  }
  Box(0,94,WIDE,54,0x1c222c);
  Box(0,147,WIDE,1,EDGE);
  for (INT32 I=0;I<6;I++) {
    INT32 X=34+I*164;
    if (I==Page) {
      for (INT32 J=0;J<53;J++) Box(X,94+J,162,1,Mix(0x1c222c,Accent,10+J));
      Box(X,145,162,3,Accent);
    }
    FORMAT(Buf,"0%u",I+1);
    Text(X+18,127,0,I==Page ? WHITE:FAINT,Buf);
    Text(X+51,128,2,I==Page ? WHITE:DIM,Pages[I]);
    Target(X,94,162,54,I,FALSE);
  }
  Box(1029,112,2,17,0x4b5260);
  Text(1060,126,0,DIM,"SECURE BOOT");
  Right(1244,127,1,Secure==1 ? TEAL:GOLD,SecureState());
}
STATIC VOID Tile(INT32 X,INT32 Icon,CHAR8 *Title,CHAR8 *Big,CHAR8 *Sub) {
  Box(X,172,390,148,EDGE);
  for (INT32 I=1;I<147;I++) Box(X+1,172+I,388,1,Mix(0x252c38,0x171b23,I*3/2));
  Box(X,172,49,3,Accent);
  Text(X+22,205,0,DIM,Title);
  Short(X+22,251,3,WHITE,Big,350);
  Short(X+22,291,1,DIM,Sub,350);
  INT32 A=X+326;
  UINT32 C=Mix(WHITE,Accent,196);
  if (Icon==0) {
    Box(A+5,191,26,26,C);
    Box(A+7,193,22,22,CARD);
    Box(A+12,198,12,12,C);
    for (INT32 I=0;I<4;I++) {
      Box(A+9+I*5,187,3,4,C); Box(A+9+I*5,217,3,4,C);
      Box(A+1,195+I*5,4,3,C); Box(A+31,195+I*5,4,3,C);
    }
  } else if (Icon==1) {
    Box(A-4,192,44,21,C); Box(A-2,194,40,17,CARD);
    for (INT32 I=0;I<4;I++) Box(A+I*10,197,6,10,C);
    for (INT32 I=0;I<10;I++) if (I!=4) Box(A-2+I*4,213,2,4,C);
  } else {
    for (INT32 I=0;I<3;I++) {
      Box(A,189+I*11,35,9,C); Box(A+2,191+I*11,31,5,CARD); Box(A+26,192+I*11,4,3,C);
    }
  }
}
STATIC VOID Quick(VOID) {
  CHAR8 Buf[28];
  FORMAT(Buf,"%u seconds",CURRENT.Seconds);
  CHAR8 *Labels[]={"POST delay","Accent color","Clock format","Open setup on"};
  CHAR8 *Values[]={CURRENT.Seconds==1 ? "1 second" : CURRENT.Seconds ? Buf:"Skip countdown",Colors[CURRENT.Color],CURRENT.Hour12?"12 hour":"24 hour",Pages[CURRENT.First]};
  Panel(834,340,412,337,"Quick settings");
  for (INT32 I=0;I<4;I++) {
    INT32 Y=406+I*65;
    BOOLEAN Hot=Focus==SET_DELAY+I;
    Box(847,Y,386,57,Hot?Mix(CARD,Accent,42):0x202631);
    Text(864,Y+34,1,Hot?WHITE:DIM,Labels[I]);
    Right(1187,Y+34,1,WHITE,Values[I]);
    Right(1217,Y+34,2,Hot?WHITE:FAINT,">");
    if (I==1) Box(1168-Width(1,Values[I]),Y+23,10,10,Accent);
    Target(847,Y,386,57,SET_DELAY+I,TRUE);
  }
}

STATIC VOID BootList(BOOLEAN Full) {
  INT32 Y=Full ? 172:340, Lines=Full?7:4;
  CHAR8 Buf[80];
  Panel(34,Y,780,677-Y,"Boot priority");
  FORMAT(Buf,"%u entries",Devices);
  Right(731,Y+33,0,DIM,Buf);
  INT32 Start=MAX(Selected-Lines+1,0);
  for (INT32 I=0;I<Lines && I+Start<Devices;I++) {
    INT32 K=I+Start, J=IndexAt(K), A=Y+65+I*54;
    BOOLEAN Hot=K==Selected, Active=Focus==ROW && Hot;
    Box(48,A,752,48,Active ? Accent:Hot ? 0x525e70:0x242a35);
    Box(49,A+1,750,46,Active ? Mix(CARD,Accent,46):0x202631);
    Box(48,A,47,48,Active ? Accent:0x323a48);
    FORMAT(Buf,"%02u",K+1);
    Text(60,A+31,2,WHITE,Buf);
    UINT32 C=Hot?WHITE:DIM;
    Box(116,A+14,25,20,C); Box(118,A+16,21,16,CARD);
    Box(121,A+26,15,2,C); Box(131,A+20,5,3,C);
    Short(162,A+30,1,WHITE,Names[J],446);
    FORMAT(Buf,"Boot%04X",Boot[J]->OptionNumber);
    Right(778,A+29,0,DIM,Buf);
    Target(48,A,752,48,ROW+K,FALSE);
  }
  if (Devices) Items[NItems++]=ROW;
  else Text(60,Y+118,1,DIM,"No active boot entries. Use F7 for Boot Maintenance.");
  Button(48,621,160,MOVE_UP,"+   Move up",FALSE);
  Button(218,621,166,MOVE_DOWN,"-   Move down",FALSE);
  Button(610,621,190,RUN,"Enter   Boot once",FALSE);
}
STATIC VOID SecurityPage(VOID) {
  Panel(34,172,644,505,"Boot protection");
  Pair(60,270,592,"Secure Boot",SecureState(),Secure==1?TEAL:GOLD);
  Pair(60,324,592,"Key mode",Setup==1?"Setup":Setup==0?"User":"Unknown",WHITE);
  Pair(60,378,592,"Platform key   /   PK",Enrollment(L"PK",&gEfiGlobalVariableGuid),WHITE);
  Pair(60,432,592,"Exchange keys   /   KEK",Enrollment(L"KEK",&gEfiGlobalVariableGuid),WHITE);
  Pair(60,486,592,"Allowed images   /   db",Enrollment(L"db",&gEfiImageSecurityDatabaseGuid),WHITE);
  Pair(60,540,592,"Revoked images   /   dbx",Enrollment(L"dbx",&gEfiImageSecurityDatabaseGuid),WHITE);
  Pair(60,594,592,"TPM 2.0",Tpm?"Present":"Not detected",Tpm?TEAL:DIM);
  Panel(698,172,548,505,"Key management");
  Text(728,279,3,WHITE,"Secure Boot configuration");
  Text(728,324,1,DIM,"Open Device Manager in Advanced Mode to manage");
  Text(728,350,1,DIM,"the keys and certificates for this virtual machine.");
  Text(728,403,1,GOLD,"The supplied preview uses unsigned boot files.");
  Text(728,430,1,DIM,"Enabling enforcement may prevent them starting.");
  Text(728,457,1,DIM,"Back up the variable store before enrolling keys.");
  Button(728,592,488,ADVANCED,"F7     Advanced Mode",TRUE);
}
STATIC VOID ToolsPage(VOID) {
  CHAR8 Buf[100];
  Panel(34,172,644,505,"Diagnostics");
  Text(60,276,2,WHITE,"Memory pattern check");
  Text(60,305,1,DIM,"Tests 16 MiB of free RAM with two alternating patterns.");
  Button(60,329,178,MEM_TEST,"Test memory",TRUE);
  Text(258,355,1,WHITE,RamTest);
  Box(60,393,592,1,EDGE);
  Text(60,438,2,WHITE,"Storage read check");
  Text(60,467,1,DIM,"Reads the first and last blocks of each attached drive.");
  Button(60,491,178,DISK_TEST,"Test storage",TRUE);
  Text(258,517,1,WHITE,DiskTest);
  Box(60,555,592,1,EDGE);
  Button(60,592,178,REFRESH,"Rescan hardware",TRUE);
  Text(258,618,1,DIM,"Update the hardware report");
  Panel(698,172,548,505,"Platform");
  Pair(724,270,496,"Processor vendor",Vendor,WHITE);
  Pair(724,320,496,"Architecture","x86-64",WHITE);
  Pair(724,370,496,"System memory",Memory,WHITE);
  FORMAT(Buf,"%Lu MiB",Capacity>>20);
  Pair(724,420,496,"Disk capacity",Buf,WHITE);
  Pair(724,470,496,"Firmware","TianoCore OVMF  /  202611",WHITE);
  Pair(724,520,496,"Developer","User 0101 + Codex",WHITE);
  Button(724,592,236,REBOOT,"Restart VM",TRUE);
  Button(974,592,246,POWER,"Shut down VM",TRUE);
}
STATIC VOID TuningPage(VOID) {
  CHAR8 Buf[56];
  Panel(34,172,644,505,"Virtual hardware");
  Text(60,272,0,DIM,"CURRENT SESSION");
  FORMAT(Buf,"%u vCPUs    /    %a",Vcpus,Memory);
  Text(60,316,3,WHITE,Buf);
  Box(60,347,592,1,EDGE);
  Text(60,392,0,DIM,"NEXT COLD START");
  for (INT32 I=0;I<2;I++) {
    INT32 Y=422+I*104;
    if (I) FORMAT(Buf,"%u MiB",Ram[CURRENT.Ram]);
    else FORMAT(Buf,"%u vCPUs",Cpus[CURRENT.Cpu]);
    Text(60,Y+28,2,WHITE,I?"System memory":"Processors");
    Button(405,Y,247,SET_CPU+I,Buf,TRUE);
    for (UINTN J=0;J<16;J++) {
      UINTN Bars=I?Ram[CURRENT.Ram]/512:Cpus[CURRENT.Cpu]*2;
      Box(60+37*J,Y+60,33,8,J<Bars ? Accent:EDGE);
    }
  }
  Panel(698,172,548,505,"Resource presets");
  CHAR8 *Choices[]={"Compact","Balanced","Performance"};
  for (INT32 I=0;I<3;I++) {
    INT32 Y=260+I*67;
    FORMAT(Buf,"%u vCPUs    /    %u MiB",Cpus[I],Ram[I==2 ? 3:I]);
    Button(724,Y,210,LOW+I,Choices[I],TRUE);
    Text(964,Y+26,1,DIM,Buf);
  }
  Box(724,468,496,1,EDGE);
  Text(724,518,2,WHITE,"Applies on the next launch");
  Text(724,557,1,DIM,"The Nautica launcher reads saved VM settings.");
  Text(724,587,1,DIM,"After saving, shut down the guest and run Start");
  Text(724,617,1,DIM,"again. An in-guest restart keeps current resources.");
}
STATIC VOID ProfilesPage(VOID) {
  CHAR8 Buf[100];
  Panel(34,172,1212,505,"Setup profiles");
  Text(60,268,1,DIM,"Capture the current quick settings, tuning and boot priority. Load a slot to review its settings before saving with F10.");
  for (INT32 I=0;I<3;I++) {
    SLOT *P=&Draft.Slots[I];
    INT32 Y=302+I*116;
    Box(60,Y,1160,99,0x222934);
    Box(60,Y,4,99,P->Used ? Palette[P->Settings.Color]:FAINT);
    FORMAT(Buf,"Profile   0%u",I+1);
    Text(90,Y+41,2,WHITE,Buf);
    if (P->Used) FORMAT(Buf,"%u s POST    /    %a    /    %u vCPUs    /    %u MiB    /    %u entries",P->Settings.Seconds,Colors[P->Settings.Color],Cpus[P->Settings.Cpu],Ram[P->Settings.Ram],P->N);
    else FORMAT(Buf,"Empty slot");
    Text(90,Y+72,1,DIM,Buf);
    Button(841,Y+29,170,SAVE_SLOT+I,P->Used?"Replace":"Capture",TRUE);
    Button(1027,Y+29,166,LOAD_SLOT+I,"Load",TRUE);
  }
}
STATIC VOID Dialog(VOID) {
  for (UINTN I=0;I<WIDE*HIGH;I++) Pixels[I]=Mix(Pixels[I],0x04060a,181);
  NTargets=NItems=0;
  CHAR8 *Title=Popup==APPLY?"Save changes and exit":Popup==HELP?"Keyboard controls":
               Popup==FACTORY?"Restore defaults":Popup==POWER?"Shut down virtual machine":
               Popup==REBOOT?"Restart virtual machine":Popup==ADVANCED?"Open Advanced Mode":
               Popup==RUN?"Boot selected device once":"Discard changes and exit";
  Panel(308,222,664,354,Title);
  if (Popup==HELP) {
    Text(338,316,1,WHITE,"Left / Right     Switch tabs         Up / Down     Select a row");
    Text(338,352,1,WHITE,"+ / -     Move a boot entry or change the selected setting");
    Text(338,388,1,WHITE,"Enter     Activate selection          F7     Open EDK II menus");
    Text(338,424,1,WHITE,"F9     Restore defaults           F10     Review and save");
    Text(338,460,1,WHITE,"Esc     Cancel a dialog or leave setup without saving");
  } else if (Popup==APPLY) {
    CHAR8 Buf[90];
    FORMAT(Buf,"%u s   /   %a   /   %a   /   %a",CURRENT.Seconds,Colors[CURRENT.Color],CURRENT.Hour12?"12 hour":"24 hour",Pages[CURRENT.First]);
    Text(338,327,2,WHITE,Buf);
    FORMAT(Buf,"Next launch    /    %u vCPUs    /    %u MiB",Cpus[CURRENT.Cpu],Ram[CURRENT.Ram]);
    Text(338,360,1,WHITE,Buf);
    Text(338,393,1,DIM,Reordered()?"Boot priority will change.":"Boot priority is unchanged.");
    Text(338,424,1,DIM,CompareMem(Saved.Slots,Draft.Slots,sizeof Saved.Slots)?"Profile changes will be saved.":"Profiles are unchanged.");
    Text(338,457,1,WHITE,"Save to this VM and continue startup?");
  } else if (Popup==FACTORY) {
    Text(338,337,1,WHITE,"Restore quick settings, 4 virtual CPUs and 4096 MiB of RAM.");
    Text(338,380,1,DIM,"Boot entries, saved profiles and security keys will be kept.");
    Text(338,423,1,DIM,"Press F10 after restoring to keep the changes.");
  } else {
    if (Popup==RUN) Short(338,338,2,WHITE,Names[IndexAt(Selected)],590);
    Text(338,391,1,Dirty()?GOLD:DIM,Dirty()?"Unsaved changes will be discarded.":"Saved settings will be kept.");
    Text(338,437,1,DIM,"Press Enter to confirm or Esc to go back.");
  }
  if (Popup!=HELP) Button(338,503,187,BACK,"Esc    Cancel",FALSE);
  Box(690,503,250,40,Accent);
  CHAR8 *OK=Popup==HELP?"Close":Popup==APPLY?"Enter    Save and exit":"Enter    Confirm";
  Text(815-Width(1,OK)/2,529,1,WHITE,OK);
  Target(690,503,250,40,CONFIRM,FALSE);
}
STATIC VOID Draw(VOID) {
  CHAR8 Buf[76];
  NTargets=NItems=0;
  Header();
  if (!Page) {
    Tile(34,0,"PROCESSOR",Cpu,Threads);
    Tile(445,1,"SYSTEM MEMORY",Memory,"Installed memory   /   SMBIOS");
    FORMAT(Buf,"%u drive%a",Disks,Disks==1?"":"s");
    CHAR8 Sub[60];
    FORMAT(Sub,"%,Lu MiB total   /   Block I/O",Capacity>>20);
    Tile(856,2,"STORAGE",Buf,Sub);
    BootList(FALSE);
    Quick();
  } else if (Page==1) {
    BootList(TRUE);
    Panel(834,172,412,505,"Boot override");
    Text(860,276,0,DIM,"SELECTED DEVICE");
    if (Devices) {
      INT32 J=IndexAt(Selected);
      Short(860,319,2,WHITE,Names[J],358);
      FORMAT(Buf,"Boot%04X    /    Priority %u of %u",Boot[J]->OptionNumber,Selected+1,Devices);
      Text(860,354,1,DIM,Buf);
    }
    Box(860,390,360,1,EDGE);
    Text(860,435,1,WHITE,"Enter starts the selected device once.");
    Text(860,468,1,DIM,"Use + or - to change the boot order.");
    Text(860,499,1,DIM,"F10 saves it for future starts.");
    Text(860,563,1,DIM,"Manage entries or boot from a file");
    Button(860,601,358,ADVANCED,"F7     Advanced Mode",TRUE);
  } else if (Page==2) SecurityPage();
  else if (Page==3) ToolsPage();
  else if (Page==4) ProfilesPage();
  else TuningPage();
  CHAR8 *Hints[]={"Select a device with Up / Down. Use + or - to move it, or Enter to boot once.",
    "Saved priority applies to normal startup. Boot once leaves the saved order intact.",
    "Security information comes from this VM's UEFI variables and TPM interface.",
    "Diagnostics run in firmware and leave the contents of attached drives unchanged.",
    "Profiles store settings and device priority in this VM. Security keys are kept separately.",
    "Enter or + / - changes the selection. Use F10 to save, then power off and launch again."};
  Box(35,704,6,6,Accent);
  Text(54,713,1,*Message ? GOLD:DIM,*Message?Message:
       (!Page && Focus!=ROW)?"Use Enter or + / - to change this setting. F10 saves changes.":Hints[Page]);
  Box(0,738,WIDE,62,0x1d222c);
  Box(0,738,WIDE,1,EDGE);
  CHAR8 *Legends[]={"F1   Help","F7   Advanced Mode","F9   Defaults","Esc   Exit","F10   Save & Exit"};
  INT32 Keys[]={HELP,ADVANCED,FACTORY,CANCEL,APPLY}, X[]={34,176,426,603,1032};
  for (INT32 I=0;I<5;I++) {
    if (I==4) { Slash(1033,739,300,61,29,Accent); Slash(1020,739,6,61,29,Accent); }
    Text(X[I]+10,776,I==4?2:1,WHITE,Legends[I]);
    Target(X[I],740,Width(1,Legends[I])+40,60,Keys[I],FALSE);
  }
  if (Popup) Dialog();
  if (Pointing) for (INT32 I=0;I<21;I++) {
    Box(MouseX,MouseY+I,MIN(I+1,15),1,0x040608);
    if (I>1 && I<19) Box(MouseX+1,MouseY+I,MIN(I-1,13),1,WHITE);
  }
  Gop->Blt(Gop,(VOID *)Pixels,EfiBltBufferToVideo,0,0,0,0,WIDE,HIGH,0);
}

STATIC VOID Tab(INT32 Index) {
  Page=Index;
  Focus=Page<2?(Devices?ROW:Page==1?ADVANCED:SET_DELAY):Page==2?ADVANCED:Page==3?MEM_TEST:Page==4?SAVE_SLOT:SET_CPU;
}
STATIC VOID Activate(INT32 Action,INT32 Step) {
  *Message=0;
  if (Action==BACK) { Popup=0; return; }
  if (Action==CONFIRM) {
    Action=Popup;
    Popup=0;
    if (Action==APPLY) ExitMode=Save()?1:0;
    if (Action==CANCEL) ExitMode=1;
    if (Action==ADVANCED) ExitMode=2;
    if (Action==RUN) ExitMode=3;
    if (Action==REBOOT || Action==POWER) gRT->ResetSystem(Action==POWER?EfiResetShutdown:EfiResetCold,EFI_SUCCESS,0,NULL);
    if (Action==FACTORY) { CURRENT=Defaults; Notice("Defaults restored. F10 saves changes."); }
    return;
  }
  if (Action<6) { Tab(Action); return; }
  if (Action>=ROW && Action<ROW+Devices) { Selected=Action-ROW; Focus=ROW; return; }
  if (Action==MOVE_UP || Action==MOVE_DOWN) {
    INT32 Other=Selected+(Action==MOVE_UP?-1:1);
    if (Other<0 || Other>=Devices) return;
    UINT16 Id=Order[Pos[Other]];
    Order[Pos[Other]]=Order[Pos[Selected]];
    Order[Pos[Selected]]=Id;
    Selected=Other;
    Focus=ROW;
  } else if (Action==RUN && !Devices) Notice("No active boot entries.");
  else if (Action==ADVANCED && !Dirty()) ExitMode=2;
  else if (Action==RUN && !Dirty()) ExitMode=3;
  else if (Action==CANCEL && !Dirty()) ExitMode=1;
  else if (Action==MEM_TEST) CheckMemory();
  else if (Action==DISK_TEST) ScanDisks(TRUE);
  else if (Action==REFRESH) { Inventory(); *DiskTest=0; Notice("Hardware refreshed."); }
  else if (Action>=SAVE_SLOT && Action<SAVE_SLOT+3) Profile(Action-SAVE_SLOT,FALSE);
  else if (Action>=LOAD_SLOT && Action<LOAD_SLOT+3) Profile(Action-LOAD_SLOT,TRUE);
  else if (Action==SET_CPU) CURRENT.Cpu=(CURRENT.Cpu+3+Step)%3;
  else if (Action==SET_RAM) CURRENT.Ram=(CURRENT.Ram+4+Step)%4;
  else if (Action>=LOW && Action<=HIGH_VM) {
    CURRENT.Cpu=(UINT8)(Action-LOW);
    CURRENT.Ram=Action==HIGH_VM ? 3:CURRENT.Cpu;
    Notice("Preset selected. Save with F10, power off and launch again to apply.");
  }
  else if (Action==SET_DELAY) CURRENT.Seconds=(CURRENT.Seconds+11+Step)%11;
  else if (Action==SET_THEME) CURRENT.Color=(CURRENT.Color+3+Step)%3;
  else if (Action==SET_CLOCK) CURRENT.Hour12^=1;
  else if (Action==SET_START) CURRENT.First=(CURRENT.First+6+Step)%6;
  else Popup=Action;
}
STATIC VOID Key(EFI_INPUT_KEY K) {
  CHAR16 C=K.UnicodeChar;
  UINT16 S=K.ScanCode;
  BOOLEAN Enter=C==CHAR_CARRIAGE_RETURN || C==' ', Escape=S==SCAN_ESC || C==27;
  if (Popup) {
    if (Enter || Escape) Activate(Enter?CONFIRM:BACK,1);
    return;
  }
  if (Escape) Activate(CANCEL,1);
  else if (S==SCAN_F1) Activate(HELP,1);
  else if (S==SCAN_F7) Activate(ADVANCED,1);
  else if (S==SCAN_F9) Activate(FACTORY,1);
  else if (S==SCAN_F10) Activate(APPLY,1);
  else if (S==SCAN_LEFT || S==SCAN_RIGHT || C==9) Activate((Page+(S==SCAN_LEFT?5:1))%6,1);
  else if ((S==SCAN_UP || S==SCAN_DOWN) && NItems) {
    INT32 Delta=S==SCAN_UP?-1:1;
    *Message=0;
    if (Focus==ROW && Selected+Delta>=0 && Selected+Delta<Devices) Selected+=Delta;
    else for (INT32 I=0;I<NItems;I++) if (Items[I]==Focus) {
      Focus=Items[(I+NItems+Delta)%NItems];
      if (Focus==ROW) Selected=Delta==1?0:Devices-1;
      break;
    }
  } else if (C=='+' || C=='=' || C=='-') {
    if (Focus==ROW) Activate(C=='-'?MOVE_DOWN:MOVE_UP,1);
    else if ((Focus>=SET_DELAY && Focus<=SET_START) || Focus==SET_CPU || Focus==SET_RAM) Activate(Focus,C=='-'?-1:1);
  } else if (Enter) Activate(Focus==ROW?RUN:Focus,1);
}
BOOLEAN NauticaSetup(VOID) {
  if (EFI_ERROR(gBS->HandleProtocol(gST->ConsoleOutHandle,&gEfiGraphicsOutputProtocolGuid,(VOID **)&Gop))) return TRUE;
  UINT32 Initial=Gop->Mode->Mode;
  if (Gop->Mode->Info->HorizontalResolution!=WIDE || Gop->Mode->Info->VerticalResolution!=HIGH) {
    UINT32 I;
    for (I=0;I<Gop->Mode->MaxMode;I++) {
      EFI_GRAPHICS_OUTPUT_MODE_INFORMATION *Mode;
      UINTN Size;
      if (EFI_ERROR(Gop->QueryMode(Gop,I,&Size,&Mode))) continue;
      BOOLEAN Match=Mode->HorizontalResolution==WIDE && Mode->VerticalResolution==HIGH;
      FreePool(Mode);
      if (Match && !EFI_ERROR(Gop->SetMode(Gop,I))) break;
    }
    if (I==Gop->Mode->MaxMode) return TRUE;
  }
  Pixels=AllocatePool(WIDE*HIGH*4);
  if (!Pixels) { Gop->SetMode(Gop,Initial); return TRUE; }
  gST->ConOut->EnableCursor(gST->ConOut,FALSE);
  ReadConfig(&Saved);
  Draft=Saved;
  Inventory();
  LoadOrder();
  Tab(CURRENT.First);
  gBS->HandleProtocol(gST->ConsoleInHandle,&gEfiAbsolutePointerProtocolGuid,(VOID **)&Mouse);
  EFI_EVENT Wait[2]={gST->ConIn->WaitForKey,NULL};
  if (!EFI_ERROR(gBS->CreateEvent(EVT_TIMER,TPL_CALLBACK,NULL,NULL,&Wait[1])) &&
      EFI_ERROR(gBS->SetTimer(Wait[1],TimerPeriodic,160000))) {
    gBS->CloseEvent(Wait[1]);
    Wait[1]=NULL;
  }
  BOOLEAN Click=FALSE, Redraw=TRUE;
  while (!ExitMode) {
    EFI_TIME T;
    if (!EFI_ERROR(gRT->GetTime(&T,NULL)) && (T.Second!=Now.Second || T.Minute!=Now.Minute || !Now.Year)) {
      Now=T; Redraw=TRUE;
    }
    if (Redraw) { Draw(); Redraw=FALSE; }
    EFI_INPUT_KEY K;
    if (!EFI_ERROR(gST->ConIn->ReadKeyStroke(gST->ConIn,&K))) {
      Pointing=FALSE;
      Key(K);
      Redraw=TRUE;
      continue;
    }
    EFI_ABSOLUTE_POINTER_STATE M;
    if (Mouse && !EFI_ERROR(Mouse->GetState(Mouse,&M)) && Mouse->Mode->AbsoluteMaxX && Mouse->Mode->AbsoluteMaxY) {
      MouseX=(INT32)(M.CurrentX*(WIDE-1)/Mouse->Mode->AbsoluteMaxX);
      MouseY=(INT32)(M.CurrentY*(HIGH-1)/Mouse->Mode->AbsoluteMaxY);
      Pointing=Redraw=TRUE;
      BOOLEAN Down=(M.ActiveButtons&EFI_ABSP_TouchActive)!=0;
      if (Down && !Click) for (INT32 I=0;I<NTargets;I++) {
        HIT H=Targets[I];
        if (MouseX>=H.X && MouseX<H.X+H.W && MouseY>=H.Y && MouseY<H.Y+H.H) {
          for (INT32 J=0;J<NItems;J++) if (Items[J]==H.Action) Focus=H.Action;
          Activate(H.Action,1);
          break;
        }
      }
      Click=Down;
    }
    UINTN Which;
    if (!Wait[1] || EFI_ERROR(gBS->WaitForEvent(2,Wait,&Which))) gBS->Stall(16000);
  }
  if (Wait[1]) gBS->CloseEvent(Wait[1]);
  FreePool(Pixels);
  if (Initial!=Gop->Mode->Mode) Gop->SetMode(Gop,Initial);
  gST->ConOut->ClearScreen(gST->ConOut);
  gST->ConOut->EnableCursor(gST->ConOut,TRUE);
  if (ExitMode==3) {
    EFI_BOOT_MANAGER_LOAD_OPTION *Chosen=Boot[IndexAt(Selected)];
    EfiBootManagerBoot(Chosen);
    if (EFI_ERROR(Chosen->Status)) {
      Print(L"Boot%04x returned %r. Continuing normal startup.\r\n",Chosen->OptionNumber,Chosen->Status);
      gBS->Stall(2000000);
    }
  }
  if (Loads) EfiBootManagerFreeLoadOptions(Loads,NLoad);
  return ExitMode==2;
}
