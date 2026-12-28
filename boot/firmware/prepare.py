"""Apply the Nautica overlay to a dedicated, pinned EDK II build tree."""
import subprocess as sp
from pathlib import Path
from PIL import ImageFont

here = Path(__file__).resolve().parent
base = "556dcfb466e9f05affeaff881d738807f8156d3c"
if sp.check_output(["git","rev-parse","HEAD"],text=True).strip()!=base:
    raise SystemExit("Expected edk2-stable202611")
ui = Path("MdeModulePkg/Application/UiApp")
bds = Path("OvmfPkg/Library/PlatformBootManagerLib")

def write(path, data):
    if not path.exists() or path.read_bytes()!=data:
        path.write_bytes(data)

def edit(path, *patches):
    raw = sp.check_output(["git","show",f"HEAD:{path}"])
    src = raw.decode().replace("\r\n","\n")
    for old,new in patches:
        if src.count(old)!=1:
            raise ValueError(old)
        src=src.replace(old,new)
    write(path,src.replace("\n","\r\n").encode())

for d, parts in ((ui,["Nautica.c","Prefs.h"]),(bds,["Splash.h","Prefs.h"])):
    for part in parts:
        write(d/part,(here/part).read_bytes())
edit(ui/"UiApp.inf",("[Sources]","[Sources]\n  Nautica.c"),
     ("[Guids]","[Guids]\n  gEfiFileSystemInfoGuid\n  gEfiGlobalVariableGuid\n  gEfiImageSecurityDatabaseGuid"),
     ("[Protocols]","[Protocols]\n  gEfiGraphicsOutputProtocolGuid\n  gEfiAbsolutePointerProtocolGuid\n  gEfiSimpleFileSystemProtocolGuid\n  gEfiMpServiceProtocolGuid\n  gEfiBlockIoProtocolGuid\n  gEfiTcg2ProtocolGuid"))
edit(ui/"FrontPage.c",("  HiiHandle = ExportFonts ();","""  BOOLEAN NauticaSetup (VOID);
  if (!NauticaSetup ()) {
    return EFI_SUCCESS;
  }
  HiiHandle = ExportFonts ();"""))
edit(Path("OvmfPkg/Include/Dsc/OvmfPkg.dsc.inc"),("[PcdsFixedAtBuild.common]",'''[PcdsFixedAtBuild.common]
  gEfiMdeModulePkgTokenSpaceGuid.PcdFirmwareVendor|L"Nautica"'''))
edit(bds/"PlatformBootManagerLib.inf",("[Protocols]","[Protocols]\n  gEfiGraphicsOutputProtocolGuid"))
menu=ui.parent/"BootManagerMenuApp"
platform=bds/"BdsPlatform.c"
source=sp.check_output(["git","show",f"HEAD:{platform}"],text=True)
i=source.index("{",source.index("\nPlatformBootManagerWaitCallback ("))
edit(platform,('#include "BdsPlatform.h"','#include "BdsPlatform.h"\n#include "Splash.h"'),
     ("  }\n}\n\nEFI_STATUS\nEFIAPI\nConnectRootBridge (","""    F2.ScanCode = SCAN_DELETE;
    EfiBootManagerAddKeyOptionVariable (NULL, (UINT16)BootOption.OptionNumber, 0, &F2, NULL);
  }
}

EFI_STATUS
EFIAPI
ConnectRootBridge ("""),
     ("  FrontPageTimeout = GetFrontPageTimeoutFromQemu ();","""  CONFIG Preferences;
  ReadConfig(&Preferences);
  FrontPageTimeout = GetFrontPageTimeoutFromQemu ();
  if (!FrontPageTimeout) FrontPageTimeout = Preferences.Current.Seconds;"""),
     ("  BootLogoEnableLogo ();","  gST->ConOut->ClearScreen (gST->ConOut);"),
     ("  SetBootOrderFromQemu ();",'''  SetBootOrderFromQemu ();
  BOOLEAN Requested;
  if (!FeaturePcdGet (PcdBootRestrictToFirmware) &&
      !RETURN_ERROR (QemuFwCfgParseBool ("opt/org.nautica/Setup", &Requested)) && Requested) {
    EFI_BOOT_MANAGER_LOAD_OPTION Menu;
    if (!EFI_ERROR (EfiBootManagerGetBootManagerMenu (&Menu))) {
      PcdSet16S (PcdPlatformBootTimeOut, 0);
      EfiBootManagerBoot (&Menu);
      EfiBootManagerFreeLoadOption (&Menu);
    }
  }'''),
     (source[i:source.index("\n}",i)],"{\n  Countdown (TimeoutRemain);"))

# Greyscale glyphs retain Inter's edges without a font interpreter in firmware.
data=bytearray()
metrics=[]
for size,face in [(14,10),(16,10),(18,12),(23,14),(32,14),(39,16)]:
    font=ImageFont.truetype("/usr/share/fonts/inter/Inter.ttc",size,index=face)
    for n in range(32,127):
        c=chr(n)
        left,top,right,bottom=font.getbbox(c,anchor="ls")
        metrics.append("{%d,%d,%d,%d,%d,%d},"%(len(data),left,top,right-left,bottom-top,round(font.getlength(c))))
        data.extend(bytes(font.getmask(c)))
pixels="\n".join(",".join(str(i) for i in data[row:row+32])+"," for row in range(0,len(data),32))
write(ui/"Inter.h",("STATIC CONST GLYPH Glyphs[]={\n"+"\n".join(metrics)+"\n};\nSTATIC CONST UINT8 Masks[]={\n"+pixels+"\n};\n").encode())

# Use the registered UiApp, leaving the upstream picker available if setup was disabled.
edit(menu/"BootManagerMenuApp.inf",("[Packages]","[Packages]\n  OvmfPkg/OvmfPkg.dec"),
     ("[LibraryClasses]","[LibraryClasses]\n  BaseMemoryLib\n  DevicePathLib"),
     ("[Guids]","[Guids]\n  gUiAppFileGuid"))
edit(menu/"BootManagerMenu.c",("  gStringPackHandle = HiiAddPackages (","""  BootOption = EfiBootManagerGetLoadOptions (&BootOptionCount, LoadOptionTypeBoot);
  for (Index = 0; Index < BootOptionCount; Index++) {
    EFI_DEVICE_PATH_PROTOCOL *Path = BootOption[Index].FilePath;
    if (DevicePathType(Path) != MEDIA_DEVICE_PATH || DevicePathSubType(Path) != MEDIA_PIWG_FW_VOL_DP ||
        !(BootOption[Index].Attributes & LOAD_OPTION_ACTIVE)) continue;
    Path = NextDevicePathNode(Path);
    if (DevicePathNodeLength(Path) != sizeof(MEDIA_FW_VOL_FILEPATH_DEVICE_PATH)) continue;
    EFI_GUID *File = EfiGetNameGuidFromFwVolDevicePathNode((VOID *)Path);
    if (File && CompareGuid(File, &gUiAppFileGuid) && IsDevicePathEnd(NextDevicePathNode(Path))) {
      EfiBootManagerBoot (&BootOption[Index]);
      Status = BootOption[Index].Status;
      EfiBootManagerFreeLoadOptions (BootOption, BootOptionCount);
      return Status;
    }
  }
  if (BootOption) EfiBootManagerFreeLoadOptions (BootOption, BootOptionCount);

  gStringPackHandle = HiiAddPackages ("""))
