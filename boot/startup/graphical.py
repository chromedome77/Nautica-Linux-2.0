"""Render the EFI menu offline. The firmware reads only fixed-size pixel rectangles."""
from pathlib import Path
import io, math, os, subprocess as sp, sys
from PIL import Image

HERE=Path(__file__).resolve().parent

def gradient(name,stops,axis=""):
    return f'<linearGradient id="{name}" {axis}>'+''.join(
        f'<stop offset="{offset}%" stop-color="#{color}"/>' for offset,color in stops)+'</linearGradient>'

vertical='x2="0" y2="1"'
defs='<defs>'+\
     gradient("face",[(0,"91979f"),(50,"bfcbd3"),(82,"e8f6ff"),(100,"bac9d2")],'x2=".42" y2="1"')+\
     gradient("edge",[(0,"f4fdff"),(35,"bac5cb"),(65,"47515b"),(100,"879198")],vertical)+\
     gradient("blue",[(0,"359fff"),(100,"0670f4")],vertical)+\
     gradient("dark",[(0,"363c41"),(100,"101317")],vertical)+\
     gradient("mint",[(0,"6df7df"),(100,"038894")],vertical)+' </defs>'

# Proportions measured from Apple's macOS 26 startup options picture (support.apple.com/102518), drawn here from scratch.
def cog(teeth,tip,root,flat=.075,foot=.21):
    """Teeth with round tips and roots: the round-joined stroke of the same paint adds 1.5 to every edge."""
    points=[]
    for i in range(teeth):
        for r,o in ((root,-foot),(tip,-flat),(tip,flat),(root,foot)):
            a=(i+o)*math.tau/teeth
            points.append(f"{(r-1.5)*math.cos(a):.2f} {(r-1.5)*math.sin(a):.2f}")
    return "M"+"L".join(points)+"Z"

def window(outer,half,curve):
    """The opening between two of three spokes. Its stroke, 2*curve wide, rounds the corners."""
    r,h=outer-curve,half+curve
    a=math.asin(h/r)
    x,y=r*math.cos(a),h
    u,v=r*math.cos(math.tau/3-a),r*math.sin(math.tau/3-a)
    return f"M{h/math.sqrt(3):.2f} {h:.2f}L{x:.2f} {y:.2f}A{r:.2f} {r:.2f} 0 0 1 {u:.2f} {v:.2f}Z"

def shadow(name,down,blur,alpha):
    return f'<filter id="{name}" filterUnits="userSpaceOnUse" x="-96" y="-96" width="192" height="192"><feDropShadow dx="0" dy="{down}" stdDeviation="{blur}" flood-color="#000" flood-opacity="{alpha}"/></filter>'

R=82
opening=window(.585*R,.058*R,.085*R)
gear=f"""<defs>{gradient("disc",[(0,"adadb2"),(100,"5c5c60")],vertical)}{gradient("rim",[(0,"c6c6ca"),(100,"98989d")],vertical)}
  <linearGradient id="cog" gradientUnits="userSpaceOnUse" x1="0" y1="-66" x2="0" y2="66"><stop stop-color="#fff"/><stop offset="1" stop-color="#d3d3d6"/></linearGradient>
  {shadow("raised",2.6,2.4,.5)}{shadow("sunk",1.4,1.3,.4)}{shadow("ground",2.6,2.6,.34)}
  <mask id="spokes" maskUnits="userSpaceOnUse" x="-90" y="-90" width="180" height="180"><rect x="-90" y="-90" width="180" height="180" fill="white"/>
   <g stroke="black" stroke-linejoin="round" stroke-width="{.17*R:.2f}">{"".join(f'<path d="{opening}" transform="rotate({t})"/>' for t in (0,120,240))}</g><circle r="{.045*R:.2f}"/></mask>
  <mask id="ring" maskUnits="userSpaceOnUse" x="-90" y="-90" width="180" height="180"><rect x="-90" y="-90" width="180" height="180" fill="white"/><circle r="{.365*R:.2f}"/></mask></defs>
 <g transform="translate(90 90)"><circle r="{R-.75}" fill="url(#disc)" stroke="url(#rim)" stroke-width="1.5" filter="url(#ground)"/>
  <g filter="url(#sunk)"><g mask="url(#ring)" opacity=".5"><path d="{cog(24,.53*R,.45*R)}" fill="#fff" stroke="#fff" stroke-width="3" stroke-linejoin="round"/></g></g>
  <g filter="url(#raised)"><g mask="url(#spokes)"><path d="{cog(36,.80*R,.685*R)}" fill="url(#cog)" stroke="url(#cog)" stroke-width="3" stroke-linejoin="round"/></g></g></g>"""

drive=f"""<defs>{gradient("metal",[(0,"d2d2d4"),(55,"bcbcbf"),(100,"a0a0a3")],vertical)}{gradient("base",[(0,"7a7b7d"),(100,"68696b")],vertical)}
  <linearGradient id="side"><stop stop-color="#77777b" stop-opacity=".75"/><stop offset=".016" stop-color="#8b8b8f" stop-opacity=".5"/><stop offset=".045" stop-color="#fff" stop-opacity=".62"/><stop offset=".085" stop-color="#fff" stop-opacity="0"/>
   <stop offset=".915" stop-color="#fff" stop-opacity="0"/><stop offset=".955" stop-color="#fff" stop-opacity=".62"/><stop offset=".984" stop-color="#8b8b8f" stop-opacity=".5"/><stop offset="1" stop-color="#77777b" stop-opacity=".75"/></linearGradient></defs>
 <path d="M19 150H161V163Q161 177 147 177H33Q19 177 19 163Z" fill="url(#base)"/>
 <path d="M19 15Q19 4 30 4H150Q161 4 161 15V163Q159 156 149 156H31Q21 156 19 163Z" fill="url(#metal)"/>
 <path d="M19 15Q19 4 30 4H150Q161 4 161 15V163Q159 156 149 156H31Q21 156 19 163Z" fill="url(#side)"/>
 <path d="M24 6.6Q26 5 30 5H150Q154 5 156 6.6" fill="none" stroke="#fff" stroke-opacity=".7" stroke-width="1.6"/>
 <path d="M66 107V55H77L103 89V55H114V107H103L77 73V107Z" fill="#8c8c8f" stroke="#e2e2e4" stroke-width="1.4" paint-order="stroke"/>"""

def badge(symbol,color="blue"):
    return drive+f'''<g transform="translate(139 139)"><circle cy="2" r="39" fill="#000" opacity=".55"/>
    <circle r="37" fill="url(#{color})" stroke="url(#face)" stroke-width="3"/>
    <g fill="none" stroke="white" stroke-width="5" stroke-linejoin="round" stroke-linecap="round">{symbol}</g></g>'''

icons=[
    ("Nautica OS",drive),
    ("Hardware Tools",'''<rect x="8" y="26" width="164" height="128" rx="19" fill="url(#edge)"/>
     <rect x="13" y="31" width="154" height="116" rx="15" fill="url(#dark)" stroke="black" stroke-width="3"/>
     <path d="M30 46V134M60 46V134M90 46V134M120 46V134M150 46V134M25 60H155M25 90H155M25 120H155" stroke="#49545b"/>
     <path d="M22 96H55L67 63L88 125L107 53L120 96H158" stroke="#54f3a0" stroke-width="6" stroke-linejoin="round" fill="none"/>'''),
    ("Recovery Desk",badge('<path d="M-19 -6A20 20 0 1 1 -18 10M-19 -19V-5H-5"/>',"mint")),
    ("Console",'''<rect x="7" y="22" width="166" height="136" rx="19" fill="url(#edge)"/>
     <rect x="12" y="27" width="156" height="125" rx="15" fill="url(#dark)" stroke="black" stroke-width="3"/>
     <path d="M40 59L69 83L40 107M80 110H119" fill="none" stroke="white" stroke-width="9"/>'''),
    ("Safe Mode",badge('<path d="M0 -22L18 -15V-1Q18 12 0 23Q-18 12 -18 -1V-15Z"/>')),
    ("Linux LTS",badge('<circle r="21"/><path d="M0 -13V0L10 7"/>',"dark")),
    ("Options",gear),
    ("Windows",badge('<path d="M-19 -19H19V19H-19ZM0 -19V19M-19 0H19"/>')),
]

def render(w,h,body,transparent=False):
    if not transparent:body='<rect width="100%" height="100%" fill="white"/>'+body
    doc=f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{w}" height="{h}" font-family="Inter">{defs}{body}</svg>'
    return Image.open(io.BytesIO(sp.check_output(["rsvg-convert"],input=doc.encode()))).convert("RGBA")

def text(label,x,y,size=25,color="#202024"):
    return f'<text x="{x}" y="{y}" fill="{color}" font-weight="500" font-size="{size}" text-anchor="middle">{label}</text>'

def draw(out):
    def pixels(im):
        out.write(im.tobytes("raw","BGRA"))
    selected='''<rect x="7" y="1" width="274" height="278" rx="28" fill="#e4e4e6"/>
      <circle cx="144" cy="322" r="30" fill="url(#blue)"/>
      <path d="M144 337V307M131 320L144 307L157 320" stroke="white" stroke-width="5" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'''
    descriptions=("Arch Linux","Diagnostics","LTS desktop","LTS text mode","Basic graphics","Fallback kernel","Startup &amp; Recovery","Boot Manager")
    for (label,icon),subtitle in zip(icons,descriptions,strict=True):
        for active in (False,True):
            body=(selected if active else "")+f'<g transform="translate(54 15)">{icon}</g>'
            body+=text(label,144,223,26)+text(subtitle,144,253,20,"#55555c")
            pixels(render(288,360,body))
    for index,label in enumerate((
        "Press Return or click the arrow to continue",
        "Starting Nautica OS in 1 second","Starting Nautica OS in 2 seconds",
        "Checking for a keyboard · 1 second","Checking for a keyboard · 2 seconds","Checking for a keyboard · 3 seconds",
        "Couldn’t read startup settings","Couldn’t load the startup file","The startup program returned")):
        pixels(render(1000,52,text(label,500,35,24,"#ae2820" if index>=6 else "#515159")))
    for c in "0123456789ABCDEF":
        pixels(render(20,32,text(c,10,25,22,"#ae2820")))
    def key(x,width,label):
        return f'<rect x="{x}" y="6" width="{width}" height="39" rx="8" fill="#f1f1f3" stroke="#d3d3d7"/>'+text(label,x+width/2,33,21)
    footer=key(209,46,"←")+key(261,46,"→")+text("Select",355,33,21)+key(443,86,"Space")+text("Pause",576,33,21)
    footer+=key(662,90,"Delete")+text("Hardware Tools",846,33,21)
    pixels(render(1200,52,'<g transform="translate(34 0)">'+footer+'</g>'))
    pixels(render(248,64,'<rect x="1" y="1" width="246" height="62" rx="31" fill="#ededf0"/>'+text("‹  Back",88,40,23)+text("Esc",172,40,21,"#626269")))
    pixels(render(27,38,'<path d="M2 2V31L10 24L16 36L22 33L16 21H25Z" fill="#141417" stroke="white" stroke-width="2" stroke-linejoin="round"/>',transparent=True))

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
