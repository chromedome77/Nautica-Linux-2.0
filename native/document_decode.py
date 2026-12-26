"""Run only inside the document sandbox. A single input and no desktop, profile or network."""
import io,json,math,os,subprocess,sys
from pathlib import Path


def web(width,height):
    # Render at the editor's CSS viewport, including overflow below it. No debugging socket.
    import base64
    incoming,writer=os.pipe()
    reader,outgoing=os.pipe()
    # Chromium has its own empty user, mount, IPC, PID and network namespaces supplied by bwrap.
    # Do not attempt nested user namespaces. The renderer never sees the session bus or display.
    args=["/usr/lib/chromium/chromium","--headless","--no-sandbox","--disable-gpu","--disable-dev-shm-usage",
          "--no-first-run","--disable-background-networking","--user-data-dir=/tmp/profile","--remote-debugging-pipe","about:blank"]
    def connect():
        os.dup2(incoming,3)
        os.dup2(outgoing,4)
        os.set_inheritable(3,True)
        os.set_inheritable(4,True)
    with subprocess.Popen(args,preexec_fn=connect,close_fds=False,stdout=subprocess.DEVNULL) as browser:
        os.close(incoming)
        os.close(outgoing)
        queue=bytearray()
        def event():
            while 0 not in queue:
                data=os.read(reader,65536)
                if not data or len(queue)>68000000:raise ValueError
                queue.extend(data)
            end=queue.index(0)
            record=json.loads(queue[:end])
            del queue[:end+1]
            return record
        session={}
        def call(method,**params):
            raw=json.dumps(dict(session,id=1,method=method,params=params)).encode()+b'\0'
            os.write(writer,raw)
            while True:
                packet=event()
                if packet.get("id")==1:return packet["result"]
        try:
            target=next(t for t in call("Target.getTargets")["targetInfos"] if t["type"]=="page")
            session.update(call("Target.attachToTarget",targetId=target["targetId"],flatten=True))
            call("Page.enable")
            call("Emulation.setScriptExecutionDisabled",value=True)
            call("Emulation.setDeviceMetricsOverride",width=width,height=height,deviceScaleFactor=1,mobile=False)
            call("Page.navigate",url="file:///item.html")
            while event().get("method")!="Page.loadEventFired":pass
            size=call("Page.getLayoutMetrics")["cssContentSize"]
            total=min(8192,math.ceil(size["height"]),18000000//width)
            result=call("Page.captureScreenshot",format="png",captureBeyondViewport=True,
                        clip=dict(x=0,y=0,width=width,height=total,scale=1))
            return base64.b64decode(result["data"])
        finally:
            browser.terminate()


def paper(params):
    import gi,cairo
    gi.require_version("Poppler","0.18")
    from gi.repository import Poppler,GLib
    doc=Poppler.Document.new_from_bytes(GLib.Bytes.new(Path("/item.pdf").read_bytes()),None)
    count=doc.get_n_pages()
    if not 0<count<=2000:raise ValueError
    output=io.BytesIO()
    exporting=params[0]=="export"
    if exporting:surface=cairo.PDFSurface(output,1,1)
    for entry in params[1].split(","):
        n,turn=map(int,entry.split(":"))
        page=doc.get_page(n)
        w,h=page.get_size()
        if not (1<=w<=32000 and 1<=h<=32000):raise ValueError
        x,y=(h,w) if turn%2 else (w,h)
        if exporting:surface.set_size(x,y)
        else:
            ratio=2200/max(w,h)
            surface=cairo.ImageSurface(cairo.FORMAT_RGB24,math.ceil(x*ratio),math.ceil(y*ratio))
        c=cairo.Context(surface)
        if not exporting:
            c.set_source_rgb(1,1,1)
            c.paint()
            c.scale(ratio,ratio)
        c.translate(x/2,y/2)
        c.rotate(math.pi*turn/2)
        c.translate(-w/2,-h/2)
        if exporting:
            page.render_for_printing(c)
            c.show_page()
        else:
            page.render(c)
            output.write(f"{count}\n".encode())
            surface.write_to_png(output)
    surface.finish()
    return output.getvalue()


if __name__=="__main__":
    sys.stdout.buffer.write(web(*map(int,sys.argv[2:])) if sys.argv[1]=="web" else paper(sys.argv[1:]))
