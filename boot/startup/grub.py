"""Build a private standalone x64 GRUB selection screen for an isolated EFI rehearsal."""
from pathlib import Path
import subprocess as sp
import sys
import shutil
import os
import tempfile
sys.path.insert(0,str(Path(__file__).resolve().parent))
import workstation as w

def build(grub,preview,out,mode):
    kit=Path(__file__).resolve().parent
    assert mode in ("2560x1440","1920x1080","1280x720")
    w.checked(preview,w.IMAGE)
    assert os.geteuid()!=0
    out.mkdir(mode=0o700)
    assets=out/"theme"
    assets.mkdir()
    theme(grub,assets,kit,mode)
    preview_disk(grub,preview,out,mode,kit,assets)

LEGACY="nautica-startup-1.1.0"

def artwork(svg):
    header=(Path(__file__).resolve().parents[2]/"assets/nautica/Nautica-Header.svg").read_text()
    # Share the vector artwork, keeping the live GRUB and EFI status labels above a dark field.
    svg("plate",654,778,f'''<defs>{header}
<radialGradient id="status"><stop offset=".52" stop-color="#061a35"/><stop offset="1" stop-color="#061a35" stop-opacity="0"/></radialGradient></defs>
<rect x="1" y="1" width="652" height="776" rx="44" fill="#061a35" fill-opacity=".91"/>
<path d="M1 150V45A44 44 0 0 1 45 1H609A44 44 0 0 1 653 45V150Z" fill="url(#nhsea)"/>
<use href="#nh-waves" transform="translate(1 9) scale(.652 .734375)"/>
<ellipse cx="536" cy="86" rx="124" ry="58" fill="url(#status)"/>
<use href="#nh-logo" transform="translate(4 24) scale(.625)"/>
<rect x="1" y="1" width="652" height="776" rx="44" fill="none" stroke="#bde6ff" stroke-opacity=".24" stroke-width="2"/>
<g font-family="Inter">
<path d="M1 150H653M52 671H602" stroke="#c0ddfb" stroke-opacity=".24" stroke-width="2"/>
<text x="54" y="731" font-size="21" fill="#ccddf1" font-weight="500">↑ ↓   Select</text>
<text x="226" y="731" font-size="21" fill="#ccddf1" font-weight="500">Enter   Start</text>
<text x="598" y="731" font-size="21" fill="#ccddf1" font-weight="500" text-anchor="end">Space   Pause</text></g>''')
    svg("active_c",582,72,'''<defs><linearGradient id="b"><stop stop-color="#087aff"/><stop offset="1" stop-color="#1263da"/></linearGradient></defs><rect width="582" height="72" rx="18" fill="url(#b)"/><path d="M543 28l8 8-8 8" stroke="white" stroke-width="3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>''')
    for key,shape in {
        "startup":'<path fill="white" stroke="none" d="M7 5H13L7 27H1ZM25 5H31L25 27H19ZM13 5H19L24 27H18Z"/>',
        "desk":'<rect x="3" y="5" width="26" height="19" rx="4"/><path d="M11 28h10M16 24v4M16 10v9M11.5 14.5h9"/>',
        "text":'<rect x="3" y="5" width="26" height="22" rx="4"/><path d="M8 12l4 4-4 4M16 21h7"/>',
        "system":'<rect x="3" y="5" width="26" height="21" rx="4"/><path d="M4 12h24M10 13v12"/>',
        "shield":'<path d="M16 3l11 4v9q-1 8-11 13Q6 24 5 16V7zM11 15l4 4 6-7"/>',
        "clock":'<circle cx="16" cy="16" r="12"/><path d="M16 9v8l5 3"/>'
    }.items():
        svg("icons/"+key,52,32,'<g transform="translate(20 0)" fill="none" stroke="#deefff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">'+shape+'</g>')

def theme(grub,assets,kit,mode):
    (assets/"icons").mkdir()
    width,height=map(int,mode.split("x"))
    s=min(width/1920,height/1080)
    def z(n):return round(n*s)
    def svg(name,w,h,body):
        data=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{z(w)}" height="{z(h)}">{body}</svg>'
        sp.run(["rsvg-convert","-o",assets/(name+".png")],input=data.encode(),check=True)
    artwork(svg)
    shutil.copyfile(kit/"Waves.jpg",assets/"Waves.jpg")
    sp.run([grub/"bin/grub-mkfont","-i","12","-n","Nautica","-s",str(z(27)),"-r","0x20-0x7e",
            "-o",assets/"body.pf2","/usr/share/fonts/inter/Inter.ttc"],check=True)
    (assets/"theme.txt").write_text(f'''desktop-image: "Waves.jpg"
desktop-image-scale-method: "crop"
title-text: ""
+ boot_menu {{
  left = {z(174)}
  top = {z(315)}
  width = {z(582)}
  height = {z(500)}
  item_font = "Nautica Regular {z(27)}"
  item_color = "#e7f3ff"
  selected_item_color = "#ffffff"
  selected_item_pixmap_style = "active_*.png"
  icon_width = {z(52)}
  icon_height = {z(32)}
  item_height = {z(72)}
  item_padding = {z(18)}
  item_spacing = {z(6)}
  item_icon_space = {z(20)}
  scrollbar = false
}}
+ label {{
  id = "__timeout__"
  left = {z(552)}
  top = {z(212)}
  width = {z(184)}
  height = {z(50)}
  color = "#98f5e3"
  font = "Nautica Regular {z(27)}"
  text = "Boot in %d s"
  align = "right"
}}
+ image {{
  left = {z(138)}
  top = {z(151)}
  width = {z(654)}
  height = {z(778)}
  file = "plate.png"
}}
''')

def preview_disk(grub,preview,out,mode,kit,assets):
    cfg=f'''set default=0
set timeout=2
set timeout_style=menu
set gfxmode={mode},auto
set gfxpayload=keep
loadfont $prefix/theme/body.pf2
terminal_output gfxterm
set theme=$prefix/theme/theme.txt
export theme
'''
    for icon,label,kernel,ram,options in (
        ("startup","Linux Startup 1.1.0","linux","initrd","startup"),
        ("desk","Recovery Desk (LTS)","linux-lts","recovery-initrd","desk"),
        ("text","Recovery console (LTS)","linux-lts","recovery-initrd","desk nautica.boot=plain"),
        ("system","Arch Linux","","",""),("shield","Arch Linux (safe mode)","","",""),
        ("clock","Arch Linux (LTS)","","","")):
        cfg+=f"menuentry '{label}' --class {icon} {{\n"
        if kernel:
            cfg+=f"""    linux (hd0,gpt1)/nautica-startup-1.1.0/{kernel} console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode={options}
    initrd (hd0,gpt1)/nautica-startup-1.1.0/{ram}
"""
        else:
            arch="linux-lts" if icon=="clock" else "arch"
            flags="nomodeset " if icon=="shield" else ""
            cfg+=f"""    linux (hd0,gpt1)/nautica-startup-1.1.0/{arch} console=ttyS0,115200 quiet {flags}panic=1 -- stable
    initrd (hd0,gpt1)/probe
"""
        cfg+="}\n"
    (out/"grub.cfg").write_text(cfg)
    sp.run([grub/"bin/grub-script-check",out/"grub.cfg"],check=True)
    modules="part_gpt fat normal configfile efi_gop gfxterm font gfxmenu jpeg png linux test echo sleep"
    sp.run([grub/"bin/grub-mkstandalone","-O","x86_64-efi","-d",grub/"lib/grub/x86_64-efi",
            "--locales=","--themes=","--fonts=","--modules="+modules,"--install-modules="+modules,
            "-o",out/"BOOTX64.EFI",f"boot/grub/grub.cfg={out}/grub.cfg",f"boot/grub/theme={assets}"],check=True)

    # Test the actual distribution kernels with a diskless probe, never an installed root.
    kernels=[d/"vmlinuz" for d in Path("/usr/lib/modules").iterdir() if
             (d/"pkgbase").is_file() and (d/"pkgbase").read_text().strip()=="linux"]
    kernel,=kernels
    disk=out/w.IMAGE
    shutil.copyfile(preview/w.IMAGE,disk)
    fat=str(disk)+"@@1M"
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        root=Path(tmp)
        for directory in ("sys","vars"):(root/directory).mkdir()
        sp.run(["cc","-Wall","-Wextra","-Werror","-Os","-static",kit.parents[1]/"native/tests/boot/init.c","-o",root/"init"],check=True)
        with (root/"probe").open("xb") as f:
            sp.run(["cpio","--quiet","--owner=0:0","-o","-H","newc"],input=b"sys\nvars\ninit\n",cwd=root,stdout=f,check=True)
        sp.run(["mmd","-i",fat,"::/"+LEGACY],check=True)
        for name in w.FILES:
            sp.run(["mmove","-i",fat,"::/"+name,"::/"+LEGACY+"/"],check=True)
        for path,name in ((out/"BOOTX64.EFI","EFI/BOOT/BOOTX64.EFI"),(kernel,LEGACY+"/arch"),(root/"probe","probe")):
            sp.run(["mcopy","-oi",fat,path,"::/"+name],check=True)
        sp.run(["mdeltree","-i",fat,"::/loader"],check=True)
    disk.chmod(0o400)
    (out/"SHA256SUMS").write_text(f"{w.digest(disk.read_bytes())}  {w.IMAGE}\n")

if __name__=="__main__":
    os.umask(0o077)
    build(*map(Path,sys.argv[1:4]),sys.argv[4])
