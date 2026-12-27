"""Read explicitly attached Native files and publish reports without replacing files."""
from contextlib import contextmanager
from pathlib import Path
import base64,io,json,os,stat,subprocess,tempfile,re,time
from host.network.router_kit import Problem
from host.core import safety

ROOTS={"Documents","Desktop","Downloads","Pictures","Screenshots","Music","Videos"}
TEXT={"txt","md","log","csv","tsv","json","xml","yaml","yml","conf","swift","py","js","html","css","rtf","cef"}
IMAGES={"png","jpg","jpeg","webp"}
LIMIT=16*1024*1024

@contextmanager
def location(home,path):
    parts=path.split("/")
    if not 2<=len(parts)<=32 or parts[0] not in ROOTS or any(not p or p.startswith(".") or not p.isprintable() or len(p.encode())>220 for p in parts):
        raise Problem("Choose a file in a Nautica folder.")
    flags=os.O_DIRECTORY|os.O_NOFOLLOW|os.O_RDONLY
    fd=os.open(home,flags)
    try:
        for p in [".local","share","pacific-native",*parts[:-1]]:
            new=os.open(p,flags,dir_fd=fd)
            os.close(fd)
            fd=new
        yield fd,parts[-1]
    finally:
        os.close(fd)

def read(home,path):
    with location(home,path) as (folder,name):
        fd=os.open(name,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=folder)
        try:
            m=os.fstat(fd)
            if not stat.S_ISREG(m.st_mode) or m.st_nlink!=1 or not 0<m.st_size<=LIMIT:
                raise Problem("Choose a nonempty regular file up to 16 MB.")
            data=os.read(fd,LIMIT+1)
            if len(data)!=m.st_size:raise Problem("File changed. Attach it again.")
            return data
        finally:os.close(fd)

def decode(ext,data,pictures=None):
    if ext=="svg":
        from host.files import svg_guard
        try:data=svg_guard.raster(data);ext="png"
        except (OSError,ValueError,subprocess.SubprocessError):
            raise Problem("SVG blocked. Choose a simple static drawing up to 512 KB or export a PNG.")
    if ext in TEXT:
        text=data[:65536].decode("utf-8-sig","replace")
        if "\0" in text:raise Problem("This file does not appear to be text.")
        return text,None
    if ext not in IMAGES|{"pdf","docx","xlsx","pcap","pcapng"}:raise Problem("Unsupported attachment type.")
    # No network, host home, credentials or other documents visible to decoders.
    with tempfile.TemporaryDirectory(dir="/dev/shm") as tmp:
        source=Path(tmp)/"attachment"
        source.write_bytes(data)
        args=["/usr/bin/bwrap","--unshare-all","--die-with-parent","--new-session","--cap-drop","ALL","--clearenv",
              "--setenv","LANG","C.UTF-8","--setenv","HOME","/tmp","--setenv","PATH","/usr/bin","--ro-bind","/usr","/usr",
              "--symlink","usr/lib","/lib64","--symlink","usr/lib","/lib","--dev","/dev","--proc","/proc","--tmpfs","/tmp",
              "--ro-bind",str(source),"/item","--ro-bind",str(Path(__file__).with_name("ai_decode.py")),"/decode.py",
              "/usr/bin/prlimit","--as=1073741824","--cpu=12","--fsize=33554432","--","/usr/bin/python3","-I","/decode.py",ext]
        try:out=json.loads(safety.output(args,timeout=18,limit=800000))
        except (OSError,ValueError,subprocess.SubprocessError):
            raise Problem("Couldn’t extract this file. Check its format and installed readers.")
        if out.get("error"):raise Problem(out["error"])
        if pictures is not None and out.get("picture") and ext in IMAGES:
            image=base64.b64decode(out["picture"],validate=True)
            if image.startswith(b"\xff\xd8") and len(image)<=400000:pictures.append(image)
        return out["text"],out.get("chart")

def attachments(home,paths,goal,pictures=None):
    from host.ai.knowledge import SECRET
    if not isinstance(paths,list) or not 1<=len(paths)<=5:raise Problem("Attach one to five files.")
    words=lambda s:{x for x in re.findall(r"\w{4,}",s.casefold()) if x not in {"with","this","that","from","have","file","what","please","these","about","document","report","attached","review","summarize","compare"}}
    terms=words(goal)
    snippets=[]
    points=[]
    for i,path in enumerate(paths,1):
        name=path.split("/")[-1]
        text,chart=decode(name.split(".")[-1].lower(),read(home,path),pictures)
        if SECRET.search(text):raise Problem("Possible credential in attachment. Remove it before sharing.")
        if not text.strip():raise Problem("No readable text. Try an OCR copy.")
        note=""
        if len(terms)>=2 and not terms & words(text+" "+name):
            note=" · Check relevance, no shared keywords"
        limit=8000//len(paths)
        sample=text[:limit].replace("\0","")
        snippets.append(f"Attachment {i} · {name}{note}\n{sample}"+("\n[Excerpt]" if len(text)>limit else ""))
        if chart and len(paths)==1:points=chart
    return "\n\n".join(snippets),points

def pdf(title,text,points):
    import cairo,gi
    gi.require_version("Pango","1.0")
    gi.require_version("PangoCairo","1.0")
    from gi.repository import Pango,PangoCairo
    out=io.BytesIO()
    surface=cairo.PDFSurface(out,595,842)
    c=cairo.Context(surface)
    def label(s,x,y,size,colour=(.1,.16,.23),bold=False):
        c.set_source_rgb(*colour)
        layout=PangoCairo.create_layout(c)
        font=Pango.FontDescription("Inter Bold" if bold else "Inter")
        font.set_absolute_size(size*Pango.SCALE)
        layout.set_font_description(font)
        layout.set_text(s,-1)
        c.move_to(x,y)
        PangoCairo.show_layout(c,layout)
        return layout
    blue=(.03,.34,.75)
    page=0
    def start():
        nonlocal page
        if page:c.show_page()
        page+=1
        label("NAUTICA AI     /     "+time.strftime("%d %b %Y"),46,36,10,blue,True)
        label(str(page),525,788,11,blue)
        c.rectangle(46,58,503,1);c.fill()
        return 78
    y=start()
    def paragraph(s,size,bold=False):
        nonlocal y
        layout=PangoCairo.create_layout(c)
        f=Pango.FontDescription("Inter Bold" if bold else "Inter")
        f.set_absolute_size(size*Pango.SCALE)
        layout.set_font_description(f)
        layout.set_width(499*Pango.SCALE)
        layout.set_wrap(Pango.WrapMode.WORD_CHAR)
        layout.set_text(s,-1)
        for row in layout.get_lines_readonly():
            if y+size*1.5>770:y=start()
            c.set_source_rgb(*(blue if bold and size==15 else (.09,.15,.23)))
            c.move_to(46,y+size)
            PangoCairo.show_layout_line(c,row)
            y+=size*1.44
        y+=4
    paragraph(title,23,True)
    y+=9
    if points:
        maximum=max(1,max(v for _,v in points))
        for k,v in points:
            label(k[:17],46,y,10)
            c.set_source_rgb(*blue);c.rectangle(182,y+2,275*v/maximum,9);c.fill()
            label(f"{v:g}",469,y,10)
            y+=19
        y+=14
    for line in text.splitlines():
        heading=line.startswith("#")
        if heading and (y>710 or title.startswith("Security audit · ") and line=="# Checks passed" and y>440):y=start()
        if heading:y+=6
        paragraph(line.lstrip("# ") if heading else line,15 if heading else 11,heading)
    surface.finish()
    return out.getvalue()

def publish(home,path,title,text,points):
    ext=path.split(".")[-1].lower()
    if ext not in ("pdf","md","txt"):raise Problem("Choose PDF, Markdown or text.")
    data=pdf(title,text,points) if ext=="pdf" else ((("# " if ext=="md" else "")+title+"\n\n")+text+"\n"+"\n".join(f"{k}   {v:g}" for k,v in points)).encode()
    with location(home,path) as (folder,name):
        temp=".nautica-"+os.urandom(16).hex()
        fd=os.open(temp,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600,dir_fd=folder)
        try:
            with os.fdopen(fd,"wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.link(temp,name,src_dir_fd=folder,dst_dir_fd=folder,follow_symlinks=False)
        finally:os.unlink(temp,dir_fd=folder)
