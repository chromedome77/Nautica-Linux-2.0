"""Snapshot the selected PDF, and render it and unsaved HTML in disposable, offline processes."""
import os,subprocess,tempfile
from pathlib import Path
from host.core import safety
from host.files import variants_service

LIMIT=48<<20


def decode(source,*args):
    web=args[0]=="web"
    with tempfile.TemporaryDirectory() as folder:
        item=Path(folder)/"item"
        item.write_bytes(source)
        cmd=["/usr/bin/bwrap","--unshare-all","--unshare-user","--disable-userns","--die-with-parent","--new-session","--cap-drop","ALL",
             "--clearenv","--ro-bind","/usr","/usr","--symlink","usr/bin","/bin","--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64",
             "--ro-bind","/etc/fonts","/etc/fonts","--proc","/proc","--dev","/dev","--size","268435456","--tmpfs","/tmp","--chdir","/tmp","--setenv","HOME","/tmp",
             "--setenv","PATH","/usr/bin","--setenv","LANG","C.UTF-8","--ro-bind",str(item),"/item.html" if web else "/item.pdf",
             "--ro-bind",str(Path(__file__).with_name("document_decode.py")),"/decode.py",
             "/usr/bin/prlimit","--cpu=12","--fsize="+str(LIMIT),"--nofile=512"]
        if not web:cmd+=["--as=1073741824"]
        return safety.output(cmd+["--","/usr/bin/python3","-I","/decode.py",*args],timeout=18,limit=LIMIT)


class Controller:
    realtime=True
    def __init__(self,files):
        self.files=files
        self.close()

    def open(self,folder):
        self.folder=folder

    def close(self):
        self.data=None
        self.shared=False
        self.pages=[]
        self.saved=[]
        self.undo=[]
        self.at=0
        if hasattr(self,"folder"):
            for name in ("page.png","copy.pdf"):(self.folder/name).unlink(missing_ok=True)

    def handle(self,packet,stopped):
        seq,op,*args=packet.decode().split("\t")
        if not seq.isdecimal():raise ValueError
        try:
            if op=="close":
                self.close()
                return None
            result=self.request(op,args)
            if result:
                if not result.startswith(b"\x89PNG"):raise ValueError
                (self.folder/"page.png").write_bytes(result)
            return f"{seq}\t{op}\t{len(self.pages)}\t{self.at}\t{int(bool(self.undo))}\t{int(self.pages!=self.saved)}\n"
        except (OSError,ValueError,IndexError,subprocess.SubprocessError,variants_service.Problem):
            return seq+"\terror\n"

    def request(self,op,args):
        if op in ("web","pdf","shared"):
            self.close()
        if op=="web":
            w,h=map(int,args)
            if not (1<=w<=4096 and 1<=h<=4096):raise ValueError
            root=self.files.own.open("")
            try:
                fd,_=variants_service.regular(".web-source",root)
                with os.fdopen(fd,"rb") as source:
                    os.unlink(".web-source",dir_fd=root)
                    data=source.read(262145)
            finally:os.close(root)
            if len(data)>262144:raise ValueError
            return decode(data,"web",str(w),str(h))
        if op=="shared":self.shared=True
        if self.shared:self.files.shared()
        if op in ("shared","pdf"):
            name,=args
            if not name.lower().endswith(".pdf"):raise ValueError
            fd,info=(self.files.other if self.shared else self.files.own).file(name)
            with os.fdopen(fd,"rb") as stream:
                if info.st_size>LIMIT:raise ValueError
                self.data=stream.read(LIMIT+1)
            if len(self.data)>LIMIT:raise ValueError
            count,image=decode(self.data,"page","0:0").split(b"\n",1)
            self.pages=[(i,0) for i in range(int(count))]
            self.saved=self.pages
            return image
        if args or not self.pages:raise ValueError
        pages=self.pages.copy()
        at=self.at
        if op=="export":
            blob=decode(self.data,op,",".join(f"{i}:{t}" for i,t in pages))
            if not blob.startswith(b"%PDF-"):raise ValueError
            (self.folder/"copy.pdf").write_bytes(blob)
            self.saved=pages
            return
        if op=="undo" and self.undo:pages,at=self.undo[-1]
        elif op in ("left","right"):
            i,t=pages[at]
            pages[at]=i,(t+(1 if op=="right" else -1))%4
        elif op in ("prev","next","earlier","later"):
            new=at+(1 if op in ("next","later") else -1)
            if not 0<=new<len(pages):raise ValueError
            if op in ("earlier","later"):pages[at],pages[new]=pages[new],pages[at]
            at=new
        elif op=="remove" and len(pages)>1:
            pages.pop(at)
            at=min(at,len(pages)-1)
        else:raise ValueError
        i,t=pages[at]
        _,image=decode(self.data,"page",f"{i}:{t}").split(b"\n",1)
        if op=="undo":self.undo.pop()
        elif pages!=self.pages:self.undo=(self.undo+[(self.pages,self.at)])[-64:]
        self.pages,self.at=pages,at
        return image
