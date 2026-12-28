// SPDX-License-Identifier: BSD-2-Clause-Patent
#include <Protocol/GraphicsOutput.h>
#include "Prefs.h"

STATIC VOID Countdown (UINT16 Left) {
  EFI_GRAPHICS_OUTPUT_PROTOCOL *G;
  EFI_GRAPHICS_OUTPUT_BLT_PIXEL_UNION Base, Accent, Ink, Muted;
  CONFIG C;
  ReadConfig(&C);
  if (EFI_ERROR(gBS->HandleProtocol(gST->ConsoleOutHandle,&gEfiGraphicsOutputProtocolGuid,(VOID **)&G)) ||
      G->Mode->Info->HorizontalResolution<600 || G->Mode->Info->VerticalResolution<360) {
    Print(L"Nautica UEFI   F2 / Del  Setup    Enter  Boot    %u s\r\n",Left);
    return;
  }
  UINTN W=G->Mode->Info->HorizontalResolution, H=G->Mode->Info->VerticalResolution, X=W/2, Y=H/2-35;
  Base.Raw=0x0b0d12; Ink.Raw=0xffffff; Muted.Raw=0xabb3bf;
  Accent.Raw=Palette[C.Current.Color];
  G->Blt(G,&Base.Pixel,EfiBltVideoFill,0,0,0,0,W,H,0);
  for (UINTN I=0; I<84; I++) {
    G->Blt(G,&Accent.Pixel,EfiBltVideoFill,0,0,X-45-I/4,Y-64+I,23,1,0);
    G->Blt(G,&Ink.Pixel,EfiBltVideoFill,0,0,X-24+I/2,Y-64+I,23,1,0);
    G->Blt(G,&Accent.Pixel,EfiBltVideoFill,0,0,X+38-I/4,Y-64+I,23,1,0);
  }
  PrintXY(X-52,Y+45,&Ink.Pixel,&Base.Pixel,L"N A U T I C A");
  PrintXY(X-164,H-92,&Muted.Pixel,&Base.Pixel,L"F2 / DEL    Setup       ENTER    Boot now");
  UINT16 Total=PcdGet16(PcdPlatformBootTimeOut);
  if (Total && Left<=Total)
    G->Blt(G,&Accent.Pixel,EfiBltVideoFill,0,0,X-164,H-50,328*Left/Total,3,0);
}
