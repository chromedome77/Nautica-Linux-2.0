"""Build the workstation EFI picker with all pixels pre-rendered. No runtime image decoders."""
from pathlib import Path
import os,sys,subprocess as sp,io
from PIL import Image,ImageOps
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from grub import artwork

choices=[("system","Arch Linux"),("startup","Hardware tools"),("desk","Recovery Desk (LTS)"),
         ("text","Recovery console (LTS)"),("shield","Arch Linux (safe mode)"),("clock","Arch Linux (LTS)")]

def draw(out):
    elements={}
    def add(name,w,h,body):
        elements[name]=body
    artwork(add)
    def render(w,h,body):
        doc=f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" font-family="Inter">{body}</svg>'
        return Image.open(io.BytesIO(sp.check_output(["rsvg-convert"],input=doc.encode()))).convert("RGBA")
    def text(label,x,y,size=27,color="white",align="start"):
        return f'<text x="{x}" y="{y}" fill="{color}" font-weight="500" font-size="{size}" text-anchor="{align}">{label}</text>'
    base=ImageOps.fit(Image.open(HERE/"Waves.jpg").convert("RGBA"),(1920,1080),Image.Resampling.LANCZOS)
    plate=elements["plate"]
    base.alpha_composite(render(654,778,plate),(138,151))
    def row(i,active):
        key,label=choices[i]
        icon=elements["icons/"+key]
        body=elements["active_c"] if active else ""
        body+=f'<g transform="translate(0 20)">{icon}</g>'+text(label,72,46)
        if i==1:body+=text("Del",506,45,23,"#c8eeff","end")
        return render(582,72,body)
    for i in range(6):base.alpha_composite(row(i,False),(174,326+78*i))
    def pixels(im):out.write(im.tobytes("raw","BGRA"))
    pixels(base)
    for i in range(6):
        y=326+78*i
        tile=base.crop((174,y,756,y+72))
        tile.alpha_composite(row(i,True))
        pixels(tile)
    for label in ("Paused","Boot in 1 s","Boot in 2 s","Boot failed","Keyboard 1 s","Keyboard 2 s","Keyboard 3 s"):
        tile=base.crop((550,211,740,263))
        tile.alpha_composite(render(190,52,text(label,188,38,26,"#ffbdaa" if label=="Boot failed" else "#98f5e3","end")))
        pixels(tile)
    pixels(render(27,38,'<path d="M2 2V31L10 24L16 36L22 33L16 21H25Z" fill="white" stroke="#021833" stroke-width="2" stroke-linejoin="round"/>'))

def build(edk,out):
    out.mkdir(mode=0o700)
    with (out/"art.bin").open("xb") as f:draw(f)
    mouse=(edk/"UsbMouseDxe.efi").read_bytes()
    if not mouse.startswith(b"MZ") or not 4096<=len(mouse)<=131072:raise ValueError("Expected the retained EDK II USB mouse driver")
    (out/"UsbMouseDxe.efi").write_bytes(mouse)
    (out/"art.s").write_text('.section .rdata,"dr"\n.balign 16\n.globl art\nart:\n.incbin "art.bin"\n.balign 16\n.globl driver,driverEnd\ndriver:\n.incbin "UsbMouseDxe.efi"\ndriverEnd:\n')
    inc=edk/"MdePkg/Include"
    for src,name in ((HERE/"picker.c","picker.o"),(out/"art.s","art.o")):
        sp.run(["clang","-target","x86_64-w64-mingw32","-ffreestanding","-fno-stack-protector","-mno-red-zone","-fshort-wchar",
                "-I",inc,"-I",inc/"X64","-Wall","-Wextra","-Werror","-Wno-unused-command-line-argument","-Os","-c",src,"-o",name],cwd=out,check=True)
    sp.run(["ld","-mi386pep","--subsystem","10","--no-insert-timestamp","--enable-reloc-section",
            "--image-base","0x10000000","--entry","efi_main","--strip-all","picker.o","art.o","-o","Nautica.efi"],cwd=out,check=True)

if __name__=="__main__":
    os.umask(0o077)
    build(*[Path(p).resolve() for p in sys.argv[1:]])
