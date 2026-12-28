// SPDX-License-Identifier: BSD-2-Clause-Patent
#define LIMIT 128
typedef struct {
  UINT8 Seconds, Color, Hour12, First, Cpu, Ram;
} LOOK;
typedef struct {
  LOOK Settings;
  UINT16 N, Order[LIMIT];
  UINT8 Used, Reserved;
} SLOT;
typedef struct {
  UINT32 Version;
  LOOK Current;
  SLOT Slots[3];
} CONFIG;

STATIC_ASSERT(sizeof(CONFIG)==808, "Nautica launcher variable layout");

STATIC EFI_GUID SetupId = {0x9d0647f3,0xbec6,0x4790,{0x81,0x4c,0x53,0xd3,0x37,0xf9,0x13,0x54}};
STATIC CONST LOOK Defaults = {3,0,0,0,1,1};
STATIC CONST UINT32 Palette[]={0xf32f49,0x268ff6,0x00b597};

STATIC BOOLEAN Valid (LOOK *L) {
  return L->Seconds <= 10 && L->Color < 3 && L->Hour12 < 2 && L->First < 6 && L->Cpu < 3 && L->Ram < 4;
}

STATIC VOID ReadConfig (CONFIG *C) {
  UINTN Size = sizeof *C;
  if (EFI_ERROR(gRT->GetVariable(L"NauticaSetup",&SetupId,NULL,&Size,C)) ||
      Size != sizeof *C || C->Version != 2 || !Valid(&C->Current)) {
    ZeroMem(C,sizeof *C);
    C->Version = 2;
    C->Current = Defaults;
  }
  for (UINTN I=0; I<3; ++I) {
    SLOT *S=&C->Slots[I];
    if (S->Used>1 || S->N>LIMIT || !Valid(&S->Settings)) ZeroMem(S,sizeof *S);
  }
}
