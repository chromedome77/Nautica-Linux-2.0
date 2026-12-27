"""One confirmed, publicly available item. No playlists, login cookies or arbitrary downloader arguments."""
from pathlib import Path
import os,re,shutil,stat,subprocess,tempfile,time
from urllib.parse import parse_qs,urlsplit
from host.core.isolation import stop

TOOL="/usr/bin/yt-dlp"
LIMIT=256*1024*1024


def source(link):
    parts=urlsplit(link)
    if parts.scheme!="https" or not link.isprintable() or len(link)>2048:raise ValueError
    if parts.netloc in ("www.youtube.com","youtube.com","m.youtube.com") and parts.path=="/watch":
        key=parse_qs(parts.query).get("v",[""])[0]
    elif parts.netloc=="youtu.be":
        key=parts.path[1:]
    elif parts.netloc in ("vimeo.com","www.vimeo.com") and re.fullmatch(r"/[0-9]{1,15}",parts.path):
        return "https://vimeo.com"+parts.path,"Vimeo "+parts.path[1:]
    else:raise ValueError
    if not re.fullmatch("[a-zA-Z0-9_-]{11}",key):raise ValueError
    return "https://www.youtube.com/watch?v="+key,"YouTube "+key


def save(file,directory,name):
    flags=os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW
    dest=os.open(Path.home(),flags)
    try:
        for part in (".local","share","pacific-native",directory):
            parent=dest
            dest=os.open(part,flags,dir_fd=parent)
            os.close(parent)
        if not stat.S_ISREG(file.lstat().st_mode) or not 0<file.stat().st_size<=LIMIT:raise ValueError
        fd=os.open(name,os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW|os.O_WRONLY,0o600,dir_fd=dest)
        try:
            with os.fdopen(fd,"wb") as target,file.open("rb") as stream:shutil.copyfileobj(stream,target)
        except BaseException:
            os.unlink(name,dir_fd=dest)
            raise
    finally:os.close(dest)


class Download:
    def __init__(self,arg):
        kind,link=arg.split("\t")
        url,name=source(link)
        if kind not in ("audio","video") or os.getenv("PACIFIC_TEST")=="1":raise ValueError
        self.directory="Music" if kind=="audio" else "Videos"
        self.name=name+(".m4a" if kind=="audio" else ".mp4")
        fmt="bestaudio[ext=m4a]" if kind=="audio" else "best[ext=mp4][height<=720]"
        if shutil.disk_usage("/dev/shm").free<LIMIT*2:raise ValueError
        self.temp=tempfile.TemporaryDirectory(dir="/dev/shm",prefix="nautica-import-")
        self.file=Path(self.temp.name)/"download"
        self.deadline=time.monotonic()+300
        try:
            self.child=subprocess.Popen([TOOL,"--ignore-config","--no-plugin-dirs","--no-cache-dir","--no-playlist","--no-part",
                        "--max-filesize",str(LIMIT),"--socket-timeout","12","--retries","1","--no-progress","--no-simulate",
                        "-f",fmt,"-o",str(self.file),"--",url],cwd=self.temp.name,env={"PATH":"/usr/bin","LANG":"C.UTF-8","HOME":self.temp.name},
                        stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        except BaseException:
            self.temp.cleanup()
            raise

    def close(self):
        stop(self.child)
        self.temp.cleanup()

    def poll(self,controller):
        if time.monotonic()>self.deadline or self.file.exists() and self.file.stat().st_size>LIMIT:raise ValueError
        if self.child.poll() is None:return None
        if self.child.returncode:raise ValueError
        save(self.file,self.directory,self.name)
        controller.close()
        return "imported\t"+self.directory+"/"+self.name+"\n"
