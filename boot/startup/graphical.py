"""Standalone second-stage menu. Use the EFI volume systemd-boot actually loaded us from."""
from pathlib import Path
import os
import subprocess as sp
import sys

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from grub import theme
import workstation as w

def build(grub,out):
    w.require(os.geteuid()!=0,"Build as an ordinary user")
    out.mkdir(mode=0o700)
    files=[]
    cfg="""set timeout=2
set default=0
set timeout_style=menu
set gfxpayload=keep
regexp --set=1:esp '^([(][^)]*[)])' "$cmdpath"
export esp
"""
    for mode in ("2560x1440","1920x1080","1280x720"):
        assets=out/mode
        assets.mkdir()
        theme(grub,assets,HERE,mode)
        files.append(f"boot/grub/{mode}={assets}")
        cfg+=f"""if [ -z "$theme" ]; then
  set gfxmode={mode}
  loadfont $prefix/{mode}/body.pf2
  if terminal_output gfxterm; then
    set theme=$prefix/{mode}/theme.txt
    export theme
  fi
fi
"""
    for key,label,kernel,initrd,mode in (
        ("startup","Linux Startup 1.1.0","linux","initrd","startup"),
        ("desk","Recovery Desk (LTS)","linux-lts","recovery-initrd","desk"),
        ("text","Recovery console (LTS)","linux-lts","recovery-initrd","desk nautica.boot=plain")):
        cfg+=f"""menuentry '{label}' --class {key} {{
  linux $esp/{w.FOLDER}/{kernel} console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={mode}
  initrd $esp/{w.FOLDER}/{initrd}
}}
"""
    for entry,key,label in zip(w.ARCH,("system","shield","clock"),("Arch Linux","Arch Linux (safe mode)","Arch Linux (LTS)")):
        cfg+=f"""menuentry '{label}' --class {key} {{
  source $esp/{w.FOLDER}/{entry}.cfg
}}
"""
    (out/"grub.cfg").write_text(cfg)
    sp.run([grub/"bin/grub-script-check",out/"grub.cfg"],check=True)
    modules="part_gpt fat normal configfile efi_gop gfxterm font gfxmenu jpeg png linux test echo sleep regexp"
    efi=out/"Nautica.efi"
    sp.run([grub/"bin/grub-mkstandalone","-O","x86_64-efi","-d",grub/"lib/grub/x86_64-efi",
            "--locales=","--themes=","--fonts=","--modules="+modules,"--install-modules="+modules,
            "-o",efi,f"boot/grub/grub.cfg={out}/grub.cfg",*files],check=True)
    sp.run([grub/"bin/grub-file","--is-x86_64-efi",efi],check=True)

if __name__=="__main__":
    os.umask(0o077)
    build(*map(Path,sys.argv[1:]))
