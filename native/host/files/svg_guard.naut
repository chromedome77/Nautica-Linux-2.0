"""Accept a bounded static vector subset. Only pixels cross into a viewer."""
from pathlib import Path
from xml.etree import ElementTree as ET
import os,re,stat,tempfile
from host.core.safety import output,bounded_file

LIMIT=512*1024
SVG="{http://www.w3.org/2000/svg}"
PNG=b"\x89PNG\r\n\x1a\n"
ELEMENTS=set("svg g defs rect path line circle ellipse polygon polyline linearGradient radialGradient stop title desc".split())
ATTRS=set("""id viewBox width height preserveAspectRatio transform x y x1 y1 x2 y2 cx cy r rx ry fx fy d points
             fill fill-rule fill-opacity stroke stroke-width stroke-linecap stroke-linejoin stroke-miterlimit
             stroke-dasharray stroke-dashoffset stroke-opacity opacity offset stop-color stop-opacity gradientUnits gradientTransform""".split())

def static(data):
    from defusedxml.ElementTree import fromstring
    if not 0<len(data)<=LIMIT or b"\0" in data:raise ValueError
    text=data.decode("utf-8-sig")
    text=re.sub(r"\A<\?xml\s[^?]{1,180}\?>","",text)
    if "<?" in text or "<!" in text:raise ValueError
    try:root=fromstring(text,forbid_dtd=True)
    except ET.ParseError as e:raise ValueError from e
    if root.tag not in ("svg",SVG+"svg"):raise ValueError
    todo=[(root,1)]
    count=0
    while todo:
        el,depth=todo.pop()
        count+=1
        el.tag=el.tag.removeprefix(SVG)
        if el.tag not in ELEMENTS or depth>24 or count>3000 or len(el.attrib)>40:raise ValueError
        if el.tag=="svg" and depth>1:raise ValueError
        for attr,val in el.attrib.items():
            if attr not in ATTRS or len(val)>65536 or not re.fullmatch(r"[-a-zA-Z0-9_#.,%()+ \r\n\t]+",val):raise ValueError
            if "url" in val.lower() and not (attr in ("fill","stroke") and re.fullmatch(r"url\(#[A-Za-z][-a-zA-Z0-9_.]{0,63}\)",val)):raise ValueError
        el.tail=el.text=None
        todo.extend((c,depth+1) for c in el)
    root.set("xmlns",SVG[1:-1])
    return ET.tostring(root,encoding="utf-8")

def raster(data,size=1536):
    safe=static(data)
    if not 1<=size<=1536:raise ValueError
    with tempfile.TemporaryDirectory(dir="/dev/shm") as folder:
        path=Path(folder)/"drawing.svg"
        path.write_bytes(safe)
        args=["/usr/bin/bwrap","--unshare-all","--unshare-user","--disable-userns","--die-with-parent","--new-session",
              "--cap-drop","ALL","--clearenv","--ro-bind","/usr","/usr","--symlink","usr/lib","/lib64","--symlink","usr/lib","/lib",
              "--dev","/dev","--tmpfs","/tmp","--ro-bind",str(path),"/drawing.svg","--","/usr/bin/prlimit","--as=536870912",
              "--cpu=3","--","/usr/bin/rsvg-convert","--keep-aspect-ratio","-w",str(size),"-h",str(size),"/drawing.svg"]
        png=output(args,timeout=5,limit=12<<20)
        if not png.startswith(PNG):raise ValueError
        return png

def icon(path):
    data=bounded_file(path,2<<20)
    if data.startswith(PNG) and len(data)>=24:
        if max(int.from_bytes(data[n:n+4],"big") for n in (16,20))>1024:raise ValueError
        return data
    return raster(data,96)

def preview(path,folder,kind):
    if not isinstance(path,Path) or path.is_dir():return path
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    try:
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_nlink!=1:raise PermissionError
        start=os.read(fd,8192)
        if path.suffix.lower() not in (".svg",".svgz") and not kind.startswith("image/svg") and not re.search(br"<(?:\w+:)?svg\b",start.replace(b"\0",b""),re.I):
            return path
        if info.st_size>LIMIT:raise ValueError
        data=start+os.read(fd,LIMIT+1)
    finally:os.close(fd)
    if len(data)!=info.st_size:raise ValueError
    dest=folder/"Drawing.png"
    dest.write_bytes(raster(data))
    return dest
