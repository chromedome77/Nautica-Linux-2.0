"""Export trusted vector sources for the Swift renderer at build time."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
THEME = ROOT/"artwork"
OUT = Path(sys.argv[1])
sys.path.insert(0,str(ROOT/"generators"))
from symbolkit import Kit
for old in OUT.glob("*@*.png"):
    old.unlink()
kit = Kit(OUT)
# Levels of the same thing move together. A play triangle sits a little to the right on purpose, and the signs of the
# viewer's bar are drawn half a point aside because their boxes have odd widths.
GROUPS = ("pk-speaker","pk-wifi")
KEEP = {"pk-play":"x","pk-play-solid":"x"}


def sign(name, svg, size=96, grid=False):
    """A small one-colour symbol. The kit centres it and makes every small size at the end."""
    kit.add(name,svg,size,next((g for g in GROUPS if name.startswith(g)),None),grid,
            "xy" if name.startswith("pk-fine-look-") else KEEP.get(name,""))


def render(name, source, size=96):
    data = source.read_bytes() if isinstance(source,Path) else source.encode()
    subprocess.run(["rsvg-convert","-w",str(size),"-h",str(size),"-o",OUT/(name+".png")],
                   input=data,check=True)


# The source tree ships only the reviewed SVGs used by the renderer.
# Assets are rendered at build time. No user icon theme is loaded at runtime.
sources=OUT.parent/"sources"
sources.mkdir(exist_ok=True)
for source in THEME.glob("*.svg"):
    (sources/source.name).write_bytes(source.read_bytes())
    if source.name.startswith(("finder-", "cube-")) and not source.stem.endswith("-symbolic"):
        render(source.stem,source)
    elif source.name.startswith("set-"):
        render(source.stem,source)
        if source.name.startswith("set-WhiteSur-"):
            (OUT/(source.stem.removeprefix("set-WhiteSur-")+".png")).write_bytes((OUT/(source.stem+".png")).read_bytes())
# Export the diagonal faces from one drawing, including a standalone vector for each palette.
diagonal=(THEME/"finder-diagonal-ink.svg").read_text()
for palette,deep,bright in [
    ("cyan","001c59","00dbfa"), ("mint","09492a","a1fbd0"), ("rose","71032c","ffc1d2"),
    ("lilac","401152","dcb1ff"), ("gold","2c2b2c","ffc400"), ("blue","053ad9","cfeefe"),
    ("coral","00474c","ff6a43")]:
    name="finder-diagonal-"+palette
    svg=diagonal.replace("#0b0b0b","#"+deep).replace("#fffaf3","#"+bright)
    (sources/(name+".svg")).write_text(svg)
    render(name,svg)

# The metal folders share the same profile, polished rim and shadow.
folder=(THEME/"folder-metal-graphite.svg").read_text()
for finish in ("graphite","silver","midnight","pearl","weave","violet","copper"):
    name="folder-metal-"+finish
    svg=folder.replace('href="#graphite"',f'href="#{finish}"')
    if f'id="{finish}-rim"' in folder:
        svg=svg.replace('id="edge" href="#rim"',f'id="edge" href="#{finish}-rim"')
    (sources/(name+".svg")).write_text(svg)
    render(name,svg)

# Finder wears its own face. The sets stay available in Icon Studio.
for name,asset in (("finder","finder"),("hybrid-imagecapture","imagecapture"),("stickies","stickies"),("imagecapture","imagecapture"),("preview","preview"),("care","care"),("screenshot","screenshot"),("player","player"),("mpv","mpv"),("blender","blender"),("activity","utilities-system-monitor"),("steam","steam"),("citrix","citrix-workspace"),("browser","web-browser"),("tern","tern"),("windowsapp","windowsapp"),
                   *((p.stem,p.stem) for p in sorted(THEME.glob("hybrid-*.svg")))):
    source=THEME/(asset+".svg")
    render(name,source)
# About: drawn for both densities, so that nothing is made smaller while it runs. The white symbols take the colour of the text.
def about(name, data, wide, high):
    for density in (1,2):
        subprocess.run(["rsvg-convert","-w",str(wide*density),"-h",str(high*density),"-o",OUT/f"pk-{name}-{density}.png"],input=data,check=True)


for source in sorted(THEME.glob("about-*.svg")):
    if source.stem.startswith("about-layers"):
        # Independent plates share the original gradients. The guide stays behind the stack.
        svg=ET.parse(source).getroot()
        plates=svg.findall("{*}g")
        for plate in plates:svg.remove(plate)
        about(source.stem,ET.tostring(svg),262,216)
        svg.remove(svg.find("{*}path"))
        for i in range(4):
            plate=next(g for g in plates if g.get("id")==f"layer-{i}")
            svg.set("viewBox",f"0 {48*i} 262 72")
            svg.set("height","72")
            svg.append(plate)
            about(f"{source.stem}-{i}",ET.tostring(svg),262,72)
            svg.remove(plate)
    else:
        size=25 if "-kit-" in source.stem else 18 if source.stem=="about-forward" else 27
        about(source.stem,source.read_bytes(),size,size)
for name,source in (('logo-solar','logo-solar-symbolic'),('logo-frame','logo-frame-symbolic'),('logo-letter','logo-letter-symbolic'),('logo-cube','cube-symbolic'),('logo-outline','cube-outline-symbolic')):
    drawing=(THEME/(source+'.svg')).read_text().replace('#363636','#ffffff')
    render(name,drawing,40)
    render(name+'-large',drawing,128)
for symbol in sorted((ROOT/"symbols").glob("*/*.svg")):
    # The bar's symbols are drawn at 18 points. Their large picture is only for unusual sizes.
    sign(symbol.stem,symbol,max(72,int(symbol.parent.name)))
# The same drawings in the bar and in Control Center.
for name,drawing in (("wifi","wifi"),("bluetooth","bluetooth"),("moon","moon"),("search","search"),("center","controls")):
    kit.copy("control-"+name,"pk-bar-"+drawing)
kit.copy("pref-wifi","pk-bar-wifi")
# Export the window control outlines and marks. Only this exporter needs Cairo.
import runpy
import cairo
title = runpy.run_path(str(ROOT/"generators/window_lights.py"))
for i, role in enumerate(title["ROLES"]):
    for mode, options in [("on",{}),("hover",dict(hover=True)),
                          ("restore",dict(hover=True,mark="restore")),
                          ("dark",dict(active=False,dark=True)),("light",dict(active=False))]:
        for size in range(10,19):
            for pixels in (size,2*size):
                face=cairo.ImageSurface(cairo.FORMAT_ARGB32,pixels,pixels)
                context=cairo.Context(face)
                context.scale(pixels/12,pixels/12)
                title["draw_light"](context,role,**options)
                face.write_to_png(str(OUT/f"light-{pixels}-{i}-{mode}.png"))

# Single-colour masks, sampled by the native renderer in either theme.
def mask(name, body, size=72):
    sign(name,f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">{body}</svg>',size)

def solid(path):
    return f'<path fill="white" stroke="none" d="{path}"/>'

def line(path):
    return f'<path d="{path}"/>'

def circle(x,y,r):
    return f'<circle cx="{x}" cy="{y}" r="{r}"/>'

for name,body in {
    'airdrop':line('M6 18A9 9 0 1 1 18 18M8 15A6 6 0 1 1 16 15M10 12A3 3 0 1 1 14 12M12 15L8 21H16Z'),
    'stage':solid('M2 9V6Q2 4 4 4H20Q22 4 22 6V9ZM2 11H11V20H4Q2 20 2 18ZM13 11H22V18Q22 20 20 20H13Z'),
    'mirror':'<rect x="2" y="4" width="20" height="16" rx="3"/>'+line("M12 16V8M8 12L12 8L16 12"),
    'brightness':circle(12,12,4)+line("M12 1V4M12 20V23M1 12H4M20 12H23M4 4L6 6M18 18L20 20M4 20L6 18M18 6L20 4"),
    'speaker-2':line('M3 8H6L12 3V21L6 16H3Z M16 9Q18 12 16 15 M20 6Q23 12 20 18'),
    'media':'<path fill="white" stroke="none" fill-rule="evenodd" d="M12 1A11 11 0 1 1 11.99 1ZM9 7V17L17 12Z"/>',
    'accessible':circle(12,4,2)+line('M5 7Q12 10 19 7M12 9V14L8 21M12 14L16 21M4 12A8 8 0 0 0 6 19M20 12A8 8 0 0 1 18 19'),
    'battery':line('M7 6H4Q2 6 2 9V15Q2 18 5 18H7M15 6H17Q20 6 20 9V15Q20 18 17 18H15M22.5 11V13')+solid('M13.5 3L6 13H11L9 21L16 10H12Z'),
    'wave':line('M2 11V13M6 7V17M10 2V22M14 6V18M18 9V15M22 11V13'),
    'hearing':line('M4 10A8 8 0 1 1 18 15L15 18Q14 23 10 22Q7 22 7 19 M8 12V9A4 4 0 0 1 16 9M9 10Q14 10 12 14L10 16'),
    'people':('<circle cx="12" cy="12" r="10.45" stroke-width="1.6"/>'
              '<circle cx="12" cy="9" r="2.95" fill="white" stroke="none"/>'
              +solid('M4.1 18.1C5.2 15.45 8.1 14.1 12 14.1S18.8 15.45 19.9 18.1A10 10 0 0 1 4.1 18.1Z')),
    'keyboard':'<rect x="1.5" y="4" width="21" height="16" rx="3"/>'+line('M5 8H5.3M10 8H10.3M14 8H14.3M19 8H19.3M5 12H5.3M10 12H10.3M14 12H14.3M19 12H19.3M8 16H16'),
    'clock':circle(12,12,10)+line('M12 5V12L9 16'),
    'voice':line('M2 11V13M6 7V17M10 3V21M14 5V19M18 8V16M22 11V13'),
    'backup':line('M2 3V9H8 M2 9A10 10 0 1 1 2.5 16 M12 6V12L16 15'),
    'vpn':line('M12 2L21 6V12Q21 19 12 22Q3 19 3 12V6ZM9 12L11 14L15 9'),
    'conditions':line('M7 10A5 5 0 1 1 16 12M12 1V2M5 3L6 4M19 3L18 4M2 9H3M21 9H22 M6 21A4 4 0 0 1 5 13A5 5 0 0 1 14 15A3 3 0 0 1 14 21Z'),
    'cloud':solid('M4.6 20A4.6 4.6 0 0 1 3.6 10.9A7.1 7.1 0 0 1 17.1 8.6A5.75 5.75 0 1 1 18.2 20Z'),
    'location':solid('M1 11L23 1L14 23L11 14Z'),
    'low':'<rect x="1.5" y="7" width="18.5" height="10" rx="2.8"/><rect x="3.8" y="9" width="4.8" height="6" rx="1" fill="white" stroke="none"/>'+line('M22.5 11V13'),
    'dark':'<path fill="white" stroke="none" fill-rule="evenodd" d="M12 1A11 11 0 1 1 11.99 1ZM12 3A9 9 0 0 1 12 21V16.5A4.5 4.5 0 0 1 12 7.5Z"/>',
    'night':line('M12 1V3M12 21V23M1 12H3M21 12H23M4 4L5.5 5.5M18.5 18.5L20 20M4 20L5.5 18.5M18.5 5.5L20 4')+circle(12,12,4.5)+solid('M8 10Q12 15 16 10L15 15L10 16Z'),
    'tone':line('M12 1V3M12 21V23M1 12H3M21 12H23M4 4L5.5 5.5M18.5 18.5L20 20M4 20L5.5 18.5M18.5 5.5L20 4')+'<path stroke-width="1.1" d="M9 8H15M7.5 10H16.5M7 12H17M7.5 14H16.5M9 16H15"/>',
    'power':solid('M13 1V10H18L10 23V14H5Z'),
    'rain':solid('M6 15A4 4 0 0 1 5 7A6 6 0 0 1 16 7A4 4 0 0 1 17 15Z')+line('M7 18L6 21M12 18L11 21M17 18L16 21'),
    'snow':line('M12 2V22M3 7L21 17M3 17L21 7M9 4L12 7L15 4M9 20L12 17L15 20')
}.items():
    mask('control-'+name,body)
# Transport glyphs use solid silhouettes. Secondary controls use the same stroke as the volume icon.
for name,body in {
    "pause":'<rect x="5.5" y="4" width="4.6" height="16" rx="1.5" fill="white" stroke="none"/><rect x="13.9" y="4" width="4.6" height="16" rx="1.5" fill="white" stroke="none"/>',
    "next":solid("M4 5.8Q4 3.6 6 4.8L15.9 10.9Q17.7 12 15.9 13.1L6 19.2Q4 20.4 4 18.2Z M17.3 5.5a1.5 1.5 0 0 1 3 0v13a1.5 1.5 0 0 1-3 0Z"),
    "previous":solid("M20 5.8Q20 3.6 18 4.8L8.1 10.9Q6.3 12 8.1 13.1L18 19.2Q20 20.4 20 18.2Z M6.7 5.5a1.5 1.5 0 0 0-3 0v13a1.5 1.5 0 0 0 3 0Z"),
    "shuffle":line("M2 6H4Q7 6 9.2 9M2 18H4Q7.5 18 10.5 13L13 9Q15 6 18 6H22M19 3L22 6L19 9M14 15Q16 18 18 18H22M19 15L22 18L19 21"),
    "repeat":line("M3 11V10Q3 6 7 6H20M17 3L20 6L17 9M21 13V14Q21 18 17 18H4M7 15L4 18L7 21"),
    "repeat-one":line("M3 11V10Q3 6 7 6H20M17 3L20 6L17 9M21 13V14Q21 18 17 18H4M7 15L4 18L7 21M10.5 10.5L12.5 9V15"),
    "queue":line("M3 5H21M3 12H21M3 19H11")+solid("M15 16Q15 15 16 15.5L21.5 18.4Q22.5 19 21.5 19.6L16 22.5Q15 23 15 22Z"),
    "video":'<rect x="2.5" y="5" width="19" height="14" rx="3"/>'+solid("M10 8.5V15.5L16 12Z"),
    "more":solid("M3 12a1.7 1.7 0 1 1 3.4 0a1.7 1.7 0 1 1-3.4 0M10.3 12a1.7 1.7 0 1 1 3.4 0a1.7 1.7 0 1 1-3.4 0M17.6 12a1.7 1.7 0 1 1 3.4 0a1.7 1.7 0 1 1-3.4 0"),
    "expand":line("M3 9V5Q3 3 5 3H9M15 3H19Q21 3 21 5V9M21 15V19Q21 21 19 21H15M9 21H5Q3 21 3 19V15"),
    "shrink":line("M3 9H9V3M15 3V9H21M21 15H15V21M9 21V15H3"),
    "rewind":line("M3 12a9 9 0 1 0 3-6.7L3 8M3 3V8H8"),
    "forward":line("M21 12a9 9 0 1 1-3-6.7L21 8M21 3V8H16"),
}.items():
    mask("pk-player-"+name,body)

mask("pk-move-window",line("M19 8V6Q19 4 17 4H4Q2 4 2 6V18Q2 20 4 20H12 M2 8H19 M11 14H22 M18 10L22 14L18 18"))
mask('pk-reset',line('M3 3.5V9H8.5 M3 9A9.1 9.1 0 1 1 3.7 16'))
mask('pk-more-circle',circle(12,12,9.5)+line('M8 12H8.1M12 12H12.1M16 12H16.1'))
render('weather','<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96"><defs><linearGradient id="bg" x2="0" y2="1"><stop stop-color="#0788f5"/><stop offset="1" stop-color="#75c3ff"/></linearGradient></defs><rect width="92" height="92" x="2" y="2" rx="21" fill="url(#bg)"/><circle cx="60" cy="35" r="18" fill="#ffcc36"/><path d="M29 73a13 13 0 0 1-3-26a20 20 0 0 1 38 3a12 12 0 0 1-1 23Z" fill="white"/></svg>')


# Image Capture. Drawn on the pixel grid, at twice the size, so thin lines stay sharp.
def fine(name, body, size=16, stroke=1, grid=True):
    sign("pk-"+name,f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" fill="none" stroke="white" stroke-width="{stroke}">{body}</svg>',size*2,grid)

def squares(*boxes):
    return "".join(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="white" stroke="none"/>' for x,y,w,h in boxes)

fine("desktops",line("M6 16H4A2 2 0 0 1 2 14V6A2 2 0 0 1 4 4H16A2 2 0 0 1 18 6V8")+
     '<rect x="6" y="8" width="16" height="12" rx="2"/>',24,1.55)
fine("stage-windows",squares((1,3,3,3),(1,8,3,3),(1,13,3,3))+'<rect x="7" y="3" width="12" height="13" rx="2"/>',20,1.65)
fine("fine-list",squares(*[(x,y,w,1) for y in (4,8,12) for x,w in ((2,1),(4,9))]))
fine("fine-grid","".join(f'<rect x="{x}" y="{y}" width="5" height="5"/>' for x in (1.5,8.5) for y in (2.5,9.5)))
fine("fine-small","".join(f'<rect x="{x}" y="{y}" width="4" height="4"/>' for x in (.5,6.5) for y in (.5,6.5)),12)
fine("fine-tick",line("M3.6 8.6L6.8 11.7L12.6 5"),stroke=2)
fine("fine-cross",line("M4.5 4.5L11.5 11.5M11.5 4.5L4.5 11.5"),stroke=2)
fine("fine-dots",squares(*[(x,y,2,2) for x in (2,7,12) for y in (2,7,12)]))
fine("fine-check",line("M2.6 8.4L6.8 12.3L14.6 4.4"),stroke=1.2)
fine("fine-refresh",line("M13.5 9A5.5 5.5 0 1 1 8 3.5H11M8.7 1.2L11 3.5L8.7 5.8"),stroke=1.1)
fine("fine-more",squares((2,7,2,2),(7,7,2,2),(12,7,2,2)))
fine("fine-folder",line("M.5 13.5V2.5H5.2L6.2 3.5H15.5V13.5ZM.5 9.5H15.5"))
sign("pk-fine-camera",'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 18 18"><path fill="white" fill-rule="evenodd" d="M6.6 3.3h4.8c.4 0 .7.2.9.5l.8 1.3h1.7c.9 0 1.6.7 1.6 1.6v6.1c0 .9-.7 1.6-1.6 1.6H3.2c-.9 0-1.6-.7-1.6-1.6V6.7c0-.9.7-1.6 1.6-1.6h1.7l.8-1.3c.2-.3.5-.5.9-.5z M9 6.2a3.3 3.3 0 1 0 0 6.6 3.3 3.3 0 0 0 0-6.6z M9 7.5a2 2 0 1 1 0 4 2 2 0 0 1 0-4z"/></svg>',40)
fine("fine-drop",'<path d="M2.2 2H7.8L5 8Z" fill="white" stroke="none"/>',10)
fine("fine-arrow",'<path d="M0 3H10L5 8Z" fill="white" stroke="none"/>',10)
mask("pk-up",line("M4 16L12 8L20 16"))

# Colored folder faces retain the tab, inset sheet and curved highlights at
# small icon sizes. The renderer adds a separate recessed symbol mask.
for color,back,top,bottom in [
    ("Red","c32735","ff9286","f0434c"), ("Orange","c05c14","ffc462","f57c1c"),
    ("Yellow","c28d14","ffeb85","f6bb20"), ("Green","239c51","88e994","30be60"),
    ("Blue","0872d5","75caff","298df5"), ("Purple","8943bc","dba1ff","a657ed"),
    ("Gray","666775","c5c6cf","858896"), ("Default","2386ce","8addff","47b5f2")]:
    render("tag-folder-"+color, f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
    <defs>
      <linearGradient id="face" x2="0" y2="1"><stop stop-color="#{top}"/><stop offset="1" stop-color="#{bottom}"/></linearGradient>
      <linearGradient id="edge" x2="0" y2="1"><stop stop-color="white" stop-opacity=".68"/><stop offset="1" stop-color="#{back}" stop-opacity=".28"/></linearGradient>
    </defs>
    <rect x="4" y="23" width="56" height="34" rx="6" fill="#111830" opacity=".12"/>
    <path fill="#{back}" d="M3 15Q3 9 9 9H23Q26 9 28 11L31 14Q32 15 36 15H55Q61 15 61 21V48Q61 55 54 55H10Q3 55 3 48Z"/>
    <rect x="6" y="18" width="52" height="19" rx="4" fill="#fff" opacity=".86"/>
    <rect x="3" y="20" width="58" height="36" rx="6" fill="url(#face)"/>
    <rect x="3.5" y="20.5" width="57" height="35" rx="5.5" fill="none" stroke="url(#edge)" stroke-width=".85"/>
    </svg>""",144)
for name, path in {
    "heart":"M12 21L3 12C-2 5 7 0 12 6C17 0 26 5 21 12Z",
    "star":"M12 1L15.4 8.1L23 9.1L17.5 14.6L18.8 22.4L12 18.7L5.2 22.4L6.5 14.6L1 9.1L8.6 8.1Z",
    "briefcase":"M8 6V3H16V6H20Q22 6 22 8V12H14V11H10V12H2V8Q2 6 4 6ZM10 6H14V5H10ZM2 13H10V15H14V13H22V19Q22 21 20 21H4Q2 21 2 19Z",
    "leaf":"M22 2Q19 4 10 5Q1 7 5 17L16 9L7 19Q21 22 22 2ZM2 21L4 18L6 20L3 23Z",
    "bolt":"M14 1L3 14H10L9 23L21 9H14Z"
}.items():
    sign("pk-"+name, f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path fill="white" fill-rule="evenodd" d="{path}"/></svg>',96)


# Extensions: one plain shape in one calm colour. The maker of an extension chooses the colour and one of the signs, and the
# person chooses the shape for all of them in Icon Studio. The desktop puts them together, so it never opens a picture that
# comes from a stranger. The names are those of IconRole.extensionShapes.
for shape,path in {
    # A box with rounded corners and a small triangle on its right edge that points to the right.
    "":"M16 10H40A10 10 0 0 1 50 20V23L59.77 30.99A1.3 1.3 0 0 1 59.77 33.01L50 41V44A10 10 0 0 1 40 54H16A10 10 0 0 1 6 44V20A10 10 0 0 1 16 10Z",
    "-triangle":"M12.97 12.97A3.5 3.5 0 0 0 7 15.45V53.5A3.5 3.5 0 0 0 10.5 57H48.55A3.5 3.5 0 0 0 51.03 51.03Z",
    "-pointer":"M18 17.41A3 3 0 0 1 22.59 14.87L45.93 29.46A3 3 0 0 1 45.93 34.54L22.59 49.13A3 3 0 0 1 18 46.59Z",
    "-square":"M20 11H44A9 9 0 0 1 53 20V44A9 9 0 0 1 44 53H20A9 9 0 0 1 11 44V20A9 9 0 0 1 20 11Z",
    "-circle":"M32 10A22 22 0 1 1 31.99 10Z"}.items():
    for color,fill in [("","4a86d8"),
        ("-Blue","4a86d8"), ("-Red","d45b5a"), ("-Orange","cc7434"), ("-Yellow","b88a22"), ("-Green","4a9a67"),
        ("-Teal","3d95a0"), ("-Purple","8f72cf"), ("-Pink","c9649a"), ("-Gray","7b7f8a")]:
        render("extension"+shape+color,f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><path fill="#{fill}" d="{path}"/></svg>',144)
for name,body in {
    "thermometer":line("M9 5A3 3 0 0 1 15 5V12.6A5 5 0 1 1 9 12.6Z")+line("M12 9V16")+solid("M12 13.9A2.7 2.7 0 1 1 11.99 13.9Z"),
    "calendar":'<rect x="3" y="4.5" width="18" height="16.5" rx="3"/>'+line("M8 2.5V6M16 2.5V6")+solid("M3 7Q3 4.5 6 4.5H18Q21 4.5 21 7V10.5H3ZM7 13H10V16H7ZM14 13H17V16H14Z"),
    "sun":solid("M12 6.8A5.2 5.2 0 1 1 11.99 6.8Z")+line("M12 1.6V3.4M12 20.6V22.4M1.6 12H3.4M20.6 12H22.4M4.7 4.7L5.9 5.9M18.1 18.1L19.3 19.3M4.7 19.3L5.9 18.1M18.1 5.9L19.3 4.7"),
    "drop":solid("M12 1.5C8.5 7 4.8 11 4.8 15.2A7.2 7.2 0 0 0 19.2 15.2C19.2 11 15.5 7 12 1.5Z"),
    "chart":''.join(f'<rect x="{x}" y="{y}" width="5" height="{21-y}" rx="1.4" fill="white" stroke="none"/>' for x,y in ((2.5,13),(9.5,8),(16.5,3))),
    "memory":'<path fill="white" stroke="none" fill-rule="evenodd" d="M8 5.5H16Q18.5 5.5 18.5 8V16Q18.5 18.5 16 18.5H8Q5.5 18.5 5.5 16V8Q5.5 5.5 8 5.5ZM9.5 9.5V14.5H14.5V9.5Z"/>'+line("M9 2.4V5M15 2.4V5M9 19V21.6M15 19V21.6M2.4 9H5M2.4 15H5M19 9H21.6M19 15H21.6"),
    "globe":circle(12,12,9.6)+line("M2.6 12H21.4M12 2.4C7.4 7 7.4 17 12 21.6C16.6 17 16.6 7 12 2.4"),
    "bell":solid("M12 2A6.4 6.4 0 0 1 18.4 8.4V12.6L20.6 16.4Q21 17.8 19.6 17.8H4.4Q3 17.8 3.4 16.4L5.6 12.6V8.4A6.4 6.4 0 0 1 12 2ZM9 19.4H15A3 3 0 0 1 9 19.4Z"),
    "document":'<path fill="white" stroke="none" fill-rule="evenodd" d="M6.5 1.8H13.6L19.5 7.7V20Q19.5 22.2 17.3 22.2H6.5Q4.5 22.2 4.5 20V4Q4.5 1.8 6.5 1.8ZM8 11.4V13.2H16V11.4ZM8 15.6V17.4H16V15.6Z"/>'
}.items():
    mask("pk-pax-"+name,body)

mask("pk-ethernet",line("M5 5L1.5 12 5 19M19 5L22.5 12 19 19")+solid("M6 11h2v2H6zM11 11h2v2h-2zM16 11h2v2h-2z"))
mask("pref-email",line("M2 5H22V19H2ZM2 5L12 13L22 5"))
mask("pref-network",circle(12,12,10)+line("M2 12h20M4 6.3Q12 9 20 6.3M4 17.7Q12 15 20 17.7M12 2C5.4 5 5.4 19 12 22C18.6 19 18.6 5 12 2M12 2V22"))

render("disk",'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
<defs><linearGradient id="a" x2="0" y2="1"><stop stop-color="#fafbfc"/><stop offset="1" stop-color="#85888d"/></linearGradient><linearGradient id="b" x2="0" y2="1"><stop stop-color="#303235"/><stop offset=".45" stop-color="#797c7d"/><stop offset="1" stop-color="#161718"/></linearGradient></defs>
<rect x="2" y="42" width="60" height="16" rx="4" fill="url(#b)"/>
<path d="M9 10Q10 7 13 7H51Q54 7 55 10L62 43Q62 46 59 46H5Q2 46 2 43Z" fill="url(#a)" stroke="#6d7377"/>
<ellipse cx="32" cy="26" rx="16" ry="13" stroke="#9ca0a3" stroke-width="1.4" fill="none"/><ellipse cx="32" cy="26" rx="4" ry="3" fill="#94999d"/>
<path d="M9 50H43" stroke="#202324" stroke-width="2"/><circle cx="54" cy="51" r="1.6" fill="#adff6b"/>
</svg>''',96)

# Preview. The same signs as in Pacific Shell, on its own grid of 60.
def tool(name, body, width, scale=14/57, x=8):
    fine("fine-"+name,f'<g transform="translate({x} 8) scale({scale:.5f}) translate(-30 -29.5)" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round">{body}</g>',grid=False)

fill='fill="white"'
turned='<rect x="3.3" y="20" width="36" height="36" rx="4"/><path d="M30 7.6L41.5 .4V14.8Z" fill="white" stroke="none"/><path d="M41 7.8C50 7.8 54 15 51.5 25.5" stroke-width="4"/>'
bent='<path d="M20 6L7 19L20 32M8 19H37C59 19 59 51 37 51H22"/>'
halves=f'<path d="M30 3V56M21 12V47H3Z"/><path d="M39 12V47H57Z" {fill}/>'
other=lambda body:f'<g transform="translate(60 0) scale(-1 1)">{body}</g>'
tool("turn-left",turned,4.6)
# The bar of the viewer: the same signs at ten points.
def small(name, body, width, x=8.5): tool("look-"+name,body,width,10/57,x)     # the middle of 33 points is half a point
small("turn",turned,4.6)
small("edit",'<path d="M4 11H33M47 11H56M4 29.5H12M26 29.5H56M4 48H29M43 48H56"/><circle cx="40" cy="11" r="6.4"/><circle cx="19" cy="29.5" r="6.4"/><circle cx="36" cy="48" r="6.4"/>',4.4)
small("share",'<path d="M20 18.5H12C9 18.5 7.5 20 7.5 23V52C7.5 55 9 56.5 12 56.5H48C51 56.5 52.5 55 52.5 52V23C52.5 20 51 18.5 48 18.5H40M30 36V3M20.5 12L30 2.6L39.5 12"/>',4.6)
round='<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="60" height="60"><rect width="60" height="60" fill="white"/>%s</mask><circle cx="30" cy="29.5" r="28.5" fill="white" stroke="none" mask="url(#m)"/>'
small("close",round%'<path d="M20.5 20L39.5 39M39.5 20L20.5 39" stroke="black" stroke-width="5.6"/>',5,8)
small("full",round%'<path d="M17 16H37.5L17 36.5ZM43.5 22.5V43H23Z" fill="black" stroke="none"/>',5,8)
tool("turn-right",other(turned),4.6)
tool("undo",bent,5)
tool("redo",other(bent),5)
tool("compare",f'<rect x="5" y="7" width="50" height="45" rx="6"/><path d="M30 7H53V52H30Z" {fill} stroke="none"/>',4.4)
tool("mirror",halves,4)
tool("topple",f'<g transform="rotate(90 30 29.5)">{halves}</g>',4)
tool("reshape",'<rect x="5" y="4" width="27" height="40" rx="4"/><path d="M39 27H55V54H15V51"/>',4.4)
tool("dropper",'<path d="M34 20L9 45L6 54L15 51L40 26"/><path d="M29 15L45 31" stroke-width="6"/><path d="M39 21L48 12" stroke-width="14"/>',4.4)

# Document Viewer, in the same fine weight as Preview.
for name,path in {
    "prev":"M10 3L5 8L10 13",
    "next":"M6 3L11 8L6 13",
    "spread":"M1 2.5H5.5Q8 2.5 8 4.5Q8 2.5 10.5 2.5H15V13H10Q8 13 8 14Q8 13 6 13H1ZM8 4V14",
    "width":"M1.5 2V14M14.5 2V14M3.5 8H12.5M6 5.5L3.5 8L6 10.5M10 5.5L12.5 8L10 10.5",
    "bookmark":"M3.5 14.5V2.5Q3.5 1.5 4.5 1.5H11.5Q12.5 1.5 12.5 2.5V14.5L8 11Z",
    "marks":"M1.5 2.5H6V10L3.75 8L1.5 10ZM8.5 3H15M8.5 7H15M8.5 11H15M1.5 14H15",
    "pen":"M2 14L2.8 10.7L11.8 1.7Q12.5 1 13.2 1.7L14.3 2.8Q15 3.5 14.3 4.2L5.3 13.2ZM10 3.5L12.5 6M8.5 14H14.5",
    "scan":"M1.5 5V2.5Q1.5 1.5 2.5 1.5H5M11 1.5H13.5Q14.5 1.5 14.5 2.5V5M14.5 11V13.5Q14.5 14.5 13.5 14.5H11M5 14.5H2.5Q1.5 14.5 1.5 13.5V11M5 5H11M8 5V11M6.5 11H9.5",
    "print":"M4 5V1.5H12V5M4 11.5H1.5V6Q1.5 5 2.5 5H13.5Q14.5 5 14.5 6V11.5H12M4 9.5H12V14.5H4ZM11.7 7.2H12.3",
    "find":"M11 11L15 15M12.5 7A5.5 5.5 0 1 1 1.5 7A5.5 5.5 0 1 1 12.5 7Z",
    "close":"M4 4L12 12M4 12L12 4",
}.items():
    fine("pdf-"+name,f'<path d="{path}" stroke-linejoin="round" stroke-linecap="round"/>',stroke=1.25,grid=False)

# The original artwork of WhiteSur replaces the drawings above that share its names. originals/originals.tsv says which file
# each one is. The files are kept as they came; only their colour becomes white, and faint parts stay faint.
from symbolkit import FINE, ink, render as picture
WHITE='<filter id="white" filterUnits="userSpaceOnUse" x="-99" y="-99" width="299" height="299"><feColorMatrix values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 0 0 0 1 0"/></filter>'

def original(path):
    svg=(ROOT/"originals"/path).read_text()
    svg=svg[svg.index("<svg"):]
    head=svg[:svg.index(">")+1]
    if not re.search(r'\sxmlns=',head):
        svg=svg.replace("<svg",'<svg xmlns="http://www.w3.org/2000/svg"',1)
    return svg

def placed(svg, box, x, y, scale):
    """The original at a place of a square box."""
    head=svg[:svg.index(">")+1]
    size=[re.search(rf'\s{side}=["\']([\d.]+)(?:px)?["\']',head) for side in ("width","height")]
    if all(size):
        size=[float(m[1]) for m in size]
    else:                                                   # without a size of its own it would fill the whole box
        size=[float(v) for v in re.search(r'viewBox=["\']([^"\']+)',head)[1].replace(","," ").split()[2:]]
        svg=re.sub(r'\s(?:width|height)=["\'][^"\']*["\']',"",head).replace("<svg",f'<svg width="{size[0]}" height="{size[1]}"',1)+svg[len(head):]
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {box} {box}"><defs>{WHITE}</defs><g filter="url(#white)">'
            f'<g transform="translate({x:.4f} {y:.4f}) scale({scale:.5f})">{svg}</g></g></svg>'), size

def measured(svg):
    return [v*24/FINE for v in ink(picture(svg,FINE))]

LEAD={"pk-speaker":"pk-speaker-3","pk-wifi":"pk-wifi"}      # the levels take the size and place of this one
fits={}
chosen=[row.split("\t") for row in (ROOT/"originals/originals.tsv").read_text().splitlines()]
for name,path in sorted(chosen,key=lambda row:row[0] not in LEAD.values()):
    (sources/("original-"+path.replace("/","-"))).write_bytes((ROOT/"originals"/path).read_bytes())
    if "/scalable/" in path:
        render(name,ROOT/"originals"/path)
        continue
    svg=original(path)
    raw,size=placed(svg,24,0,0,1)
    if name.startswith("pk-bar-"):
        # One unit is one point in the bar, as its maker drew it, so the edges stay on whole pixels.
        a,b=((18-side)//2 for side in size)
        sign(name,placed(svg,18,a,b,1)[0],72,True)
        continue
    group=next((g for g in GROUPS if name.startswith(g)),None)
    if group not in fits or group is None:
        old=measured(kit.items[name]["svg"]) if name in kit.items else [3,3,21,21]
        new=measured(raw)
        scale=min((old[2]-old[0])/(new[2]-new[0]),(old[3]-old[1])/(new[3]-new[1]))
        fit=((old[0]+old[2]-(new[0]+new[2])*scale)/2,(old[1]+old[3]-(new[1]+new[3])*scale)/2,scale)
        if group: fits[group]=fit
    else:
        fit=fits[group]
    if name not in kit.items:
        print("new symbol:",name)
    sign(name,placed(svg,24,*fit)[0],kit.items[name]["large"] if name in kit.items else 72)

# The round buttons of a toolbar. All three share the circle of the original information symbol, and the sign inside it is an
# original too, so they have one size, one line and one centre.
def ringed(name,path="",scale=1):
    info=original("src/status/symbolic/dialog-information-symbolic.svg")
    parts=re.search(r'\sd=["\']([^"\']+)["\']',info)[1]
    circle=parts[:parts.index("m 0,2.75")] if path else parts
    inside=f'<g transform="translate({8-8*scale:.3f} {8-8*scale:.3f}) scale({scale})">{original(path)}</g>' if path else ""
    sign(name,f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><defs>{WHITE}</defs><g filter="url(#white)"><path d="{circle}" fill="#363636"/>{inside}</g></svg>',72)
ringed("pk-ring-info")
ringed("pk-ring-stop","src/actions/symbolic/window-close-symbolic.svg",0.8)
ringed("pk-ring-more","src/actions/symbolic/view-more-symbolic.svg",0.75)

panes=(ROOT/"panes.plist").read_bytes()
for page in (p for group in plistlib.loads(panes) for p in group):
    key="pref-"+page["Identifier"]
    if key=="pref-vpn" or key not in kit.items:
        kit.copy(key,{"pref-appaccess":"pref-displays","pref-shortcuts":"pref-keyboard","pref-vpn":"pk-lock","pref-traffic":"pref-network","pref-docktheme":"pref-dock","pref-sharing":"pk-shared"}.get(key,"pk-controls"))
(OUT/"panes.plist").write_bytes(panes)
kit.export()
