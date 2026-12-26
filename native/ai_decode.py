"""Runs inside a disposable decoder namespace with one read-only document."""
from collections import Counter
from pathlib import Path
import base64,io,json,subprocess,sys,zipfile

def office(source,ext):
    from defusedxml import ElementTree
    with zipfile.ZipFile(source) as archive:
        def root(key):
            if archive.getinfo(key).file_size>8*1024*1024:raise ValueError
            return ElementTree.fromstring(archive.read(key))
        if ext=="docx":
            return "\n".join("".join(t.text or "" for t in p.findall(".//{*}t")) for p in root("word/document.xml").iterfind(".//{*}p"))
        strings=["".join(s.itertext()) for s in root("xl/sharedStrings.xml")] if "xl/sharedStrings.xml" in archive.namelist() else []
        def cell(c):
            v=c.findtext("{*}v","")
            if c.get("t")=="s":return strings[int(v)][:250]
            return v if v else "".join(c.itertext())[:250]
        rows=root("xl/worksheets/sheet1.xml").findall(".//{*}row")
        return "First worksheet\n"+"\n".join(" | ".join(cell(c) for c in row[:40]) for row in rows[:200])

def capture_summary(rows,full):
    counts=Counter()
    ports=Counter()
    size=retries=0
    for n,tcp,udp,retry in rows:
        proto="TCP" if tcp else "UDP" if udp else "Other"
        counts[proto]+=1
        size+=int(n)
        retries+=bool(retry)
        port=(tcp or udp).split(",")[0]
        if port.isdecimal():ports[proto+" "+port]+=1
    info=f"TShark · {retries} possible TCP retransmissions" if full else "Basic libpcap summary · install wireshark-cli for retransmission analysis. Encapsulation, fragments and unsupported headers can appear as Other."
    return dict(text=f"Capture sample · {sum(counts.values())} frames · {size} bytes\n"+info+"\nObserved destination ports by frames\n"+"\n".join(f"{p} · {n}" for p,n in ports.most_common(12))+"\nOnly traffic visible at the capture point is included.",chart=counts.most_common())

def offline_frames(path):
    import ctypes as c
    class Header(c.Structure):
        _fields_=[("time",c.c_long*2),("captured",c.c_uint32),("length",c.c_uint32)]
    try:lib=c.CDLL("libpcap.so.1")
    except OSError:raise FileNotFoundError("libpcap or wireshark-cli")
    lib.pcap_open_offline.argtypes=[c.c_char_p,c.c_char_p]
    lib.pcap_open_offline.restype=c.c_void_p
    lib.pcap_datalink.argtypes=lib.pcap_close.argtypes=[c.c_void_p]
    lib.pcap_close.restype=None
    header=c.POINTER(Header)()
    data=c.c_void_p()
    lib.pcap_next_ex.argtypes=[c.c_void_p,c.POINTER(type(header)),c.POINTER(c.c_void_p)]
    reader=lib.pcap_open_offline(str(path).encode(),c.create_string_buffer(256))
    if not reader:raise ValueError
    try:
        link=lib.pcap_datalink(reader)
        offset={1:14,12:0,113:16,276:20}.get(link)
        if offset is None:raise ValueError
        for _ in range(15000):
            status=lib.pcap_next_ex(reader,c.byref(header),c.byref(data))
            if status==-2:return
            if status!=1:raise ValueError
            b=c.string_at(data,min(128,header.contents.captured))
            ip=b[offset:]
            tcp=udp=""
            ethertype=b[{1:12,113:14,276:0}.get(link,0):][:2]
            if link!=12 and ethertype not in (b"\x08\x00",b"\x86\xdd"):ip=b""
            if len(ip)>=20 and ip[0]>>4==4 and not int.from_bytes(ip[6:8],"big")&0x1fff:
                proto,start=ip[9],(ip[0]&15)*4
            elif len(ip)>=40 and ip[0]>>4==6:proto,start=ip[6],40
            else:proto,start=0,0
            if 20<=start<=len(ip)-4:
                port=str(int.from_bytes(ip[start+2:start+4],"big"))
                if proto==6:tcp=port
                if proto==17:udp=port
            yield header.contents.length,tcp,udp,False
    finally:lib.pcap_close(reader)

def extract(path,ext):
    def run(tool,*args):
        if not Path("/usr/bin/"+tool).is_file():raise FileNotFoundError(tool)
        return subprocess.check_output([tool,*args],timeout=13,stderr=subprocess.DEVNULL).decode("utf8","replace")
    if ext in ("docx","xlsx"):return dict(text=office(path,ext)[:32000])
    if ext=="pdf":
        text=run("pdftotext","-l","25","-layout",path,"-")[:32000]
        if text.strip():return dict(text="PDF · up to 25 pages\n"+text)
        run("pdftoppm","-singlefile","-scale-to","1850","-png",path,"/tmp/page")
        path="/tmp/page.png"
    if ext in ("pcap","pcapng"):
        if not Path("/usr/bin/tshark").is_file():return capture_summary(offline_frames(path),False)
        raw=run("tshark","-n","-r",path,"-c","15000","-T","fields","-e","frame.len","-e","tcp.dstport","-e","udp.dstport","-e","tcp.analysis.retransmission")
        return capture_summary((line.split("\t") for line in raw.splitlines()),True)
    from PIL import Image
    Image.MAX_IMAGE_PIXELS=16000000
    with Image.open(path) as im:
        if im.width*im.height>16000000:raise ValueError
        desc=f"{im.format} image · {im.width} × {im.height}"
        from PIL import ImageOps
        im.thumbnail((1800,1800))
        clean=ImageOps.exif_transpose(im).convert("RGB")
        clean.info.clear()
        clean.save("/tmp/scan.png")
        clean.thumbnail((1152,1152))
        for quality in (85,65,45,30):
            buf=io.BytesIO()
            clean.save(buf,"JPEG",quality=quality)
            if buf.tell()<=400000:break
        jpeg=base64.b64encode(buf.getvalue()).decode() if buf.tell()<=400000 else None
    if not Path("/usr/bin/tesseract").is_file():return dict(text=desc+"\nLocal OCR unavailable. Use Codex to analyze the picture or install Tesseract and a language pack.",picture=jpeg)
    return dict(text=desc+"\nOCR\n"+(run("tesseract","/tmp/scan.png","stdout")[:32000].strip() or "No text recognized."),picture=jpeg)

if __name__=="__main__":
    try:reply=extract("/item",sys.argv[1])
    except FileNotFoundError as e:reply=dict(error="Missing reader · "+str(e)[:60])
    except Exception:reply=dict(error="This document could not be read. Check its type and size.")
    print(json.dumps(reply,ensure_ascii=False))
