"""Render immutable KMS scanouts at build time. The guest never parses fonts or SVG as root."""
from pathlib import Path
import subprocess as sp
import math

HERE=Path(__file__).resolve().parent

def logo():
    art=HERE.parent/"native/artwork"
    def shape(name):
        return (art/f"logo-{name}-symbolic.svg").read_text().split(">",1)[1].split("</svg>")[0].replace("#363636","url(#aurora)")
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><defs><linearGradient id="aurora" x2="1" y2="1"><stop stop-color="#54ffd2"/><stop offset=".52" stop-color="#5ccaff"/><stop offset="1" stop-color="#c89aff"/></linearGradient></defs>'+shape("frame")+shape("letter")+"</svg>"

def frame(n):
    login=n>=7
    artwork=logo().replace('<svg ','<svg width="100" height="100" x="590" y="219" ')
    waves=[]
    for i in range(42):
        points=" ".join(f"{x},{634+i*3.6+61*math.sin(x/194+i*.035)-45*math.cos(x/126-i*.05):.1f}" for x in range(-10,1301,8))
        waves.append(f'<polyline points="{points}" stroke="url(#tide)" stroke-opacity="{.38-i*.007:.3f}" fill="none"/>')
    def label(x,y,size,value,fill="#f5faff",weight=500,family="JetBrains Mono"):
        return f'<text x="{x}" y="{y}" font-family="{family}" font-size="{size}" font-weight="{weight}" fill="{fill}" text-anchor="middle">{value}</text>'
    def bar(x,y,w,h,r,fill,stroke="none"):
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" stroke="{stroke}"/>'
    parts=[artwork,label(640,374,49,"Nautica OS",weight=630,family="Inter")]
    if login:
        parts+=[label(640,416,18,"nautica", "#acd3ef"),
                bar(454,450,372,56,14,"#10243e","#5297df"),label(600,485,17,"Guest code","#aec9e3"),
                bar(771,458,46,40,10,"#176cde"),'<path d="M802 471v9h-17m6-6-6 6 6 6" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"/>',
                label(640,545,15,"Code rejected. Try again." if n==8 else "Type your code   ·   Press Enter or click the arrow", "#ffafa7" if n==8 else "#b3c5dd")]
    else:
        caption=("Linux kernel","Memory ready","Display and input ready","System image checked","Console ready","Starting sign-in")[n-1]
        parts+=[bar(458,454,364,6,3,"#233a54"),bar(458,454,round(364*n/6),6,3,"url(#progress)"),
                label(640,502,17,f"{caption}   ·   {100*n//6}%","#b3d3ed")]
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="800" viewBox="0 0 1280 800">
<defs>
 <radialGradient id="night" cx="48%" cy="24%" r="82%"><stop stop-color="#123152"/><stop offset=".6" stop-color="#081526"/><stop offset="1" stop-color="#040a14"/></radialGradient>
 <linearGradient id="tide"><stop stop-color="#50dcf4"/><stop offset=".45" stop-color="#2675ab" stop-opacity=".24"/><stop offset="1" stop-color="#938af8"/></linearGradient>
 <linearGradient id="progress"><stop stop-color="#418bff"/><stop offset="1" stop-color="#76eedb"/></linearGradient>
</defs>
<rect width="1280" height="800" fill="url(#night)"/>
{"".join(waves)}
{"".join(parts)}
</svg>'''

def install(root):
    directory=root/"etc/nautica"
    directory.mkdir()
    for n in range(1,9):
        png=sp.check_output(["rsvg-convert"],input=frame(n).encode())
        raw=sp.check_output(["ffmpeg","-loglevel","error","-i","pipe:0","-threads","1","-pix_fmt","bgra","-f","rawvideo","pipe:1"],input=png)
        if len(raw)!=1280*800*4:raise ValueError("Invalid KMS scanout")
        (directory/str(n)).write_bytes(raw)
