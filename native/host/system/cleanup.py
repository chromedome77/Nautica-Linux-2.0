#!/usr/bin/python3 -I
"""Terminal review and sign-in maintenance for the signed-in account."""
import hashlib,os,plistlib,pwd,stat,subprocess,sys,time
from contextlib import contextmanager
from pathlib import Path

TRASH=".local/share/pacific-native/Trash"
SERVICES=".local/share/pacific-native/Preferences/org.pacific.services.plist"
HELPER="/usr/lib/pacific-native/native-cleanup"
MONTH=30*86400
DIR=os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC
SCOPES={"trash":"Finder Trash","caches":"app caches","both":"Finder Trash and app caches"}

def mount(fd):
    return next(x for x in Path(f"/proc/self/fdinfo/{fd}").read_text().splitlines() if x.startswith("mnt_id:"))

@contextmanager
def folder(home,parts):
    fd=os.open(home,DIR)
    try:
        origin=mount(fd)
        for name in parts:
            if name in ("",".","..") or "/" in name:raise PermissionError
            child=os.open(name,DIR,dir_fd=fd)
            os.close(fd)
            fd=child
            info=os.fstat(fd)
            if info.st_uid!=os.getuid() or info.st_mode&0o022 or mount(fd)!=origin:raise PermissionError
        yield fd
    finally:os.close(fd)

def names(home,path):
    try:
        with folder(home,path.split("/")) as fd:return sorted(os.listdir(fd))
    except OSError:return []

def running():
    result=set()
    for proc in Path("/proc").iterdir():
        if not proc.name.isdecimal():continue
        try:
            if proc.stat().st_uid==os.getuid():result.add((proc/"comm").read_text(errors="replace").strip().lower())
        except OSError:continue
    return result

def roots(home,scope,active):
    if scope!="caches":yield TRASH
    if scope=="trash":return
    for size in ("normal","large","x-large","xx-large"):yield ".cache/thumbnails/"+size
    yield ".cache/fontconfig"
    yield ".cache/mesa_shader_cache"
    if not any(s.startswith(("firefox","librewolf")) for s in active):
        for name in names(home,".cache/mozilla/firefox"):
            yield ".cache/mozilla/firefox/"+name+"/cache2/entries"
    if not any(s.startswith(("chrome","chromium")) for s in active):
        for name in names(home,".cache/chromium"):
            if name=="Default" or name.startswith("Profile ") and name[8:].isdecimal():
                yield ".cache/chromium/"+name+"/Cache/Cache_Data"
    if not any(s.startswith(("webkit","pacific-browser","browser")) for s in active):
        yield ".cache/pacific-browser/webkit/WebKitCache"

def scan(home,scope,cutoff=None,active=None):
    if scope not in SCOPES or cutoff is not None and scope!="caches":raise ValueError
    rows=[]
    def visit(root,parts):
        if len(parts)>40:return
        try:
            with folder(home,parts) as fd:
                for name in sorted(os.listdir(fd)):
                    path=(*parts,name)
                    info=os.stat(name,dir_fd=fd,follow_symlinks=False)
                    if info.st_uid!=os.getuid():continue
                    if stat.S_ISDIR(info.st_mode):
                        visit(root,path)
                        if root!=TRASH:continue
                    elif not stat.S_ISREG(info.st_mode) or info.st_nlink!=1:continue
                    elif cutoff is not None and max(info.st_atime,info.st_mtime)>=cutoff:continue
                    elif root.startswith(".cache/thumbnails/") and not name.endswith(".png"):continue
                    elif root==".cache/fontconfig" and ".cache-" not in name:continue
                    if len(rows)>=250000:raise ValueError("Too many items. Review in Finder.")
                    rows.append((root,path,info))
        except (FileNotFoundError,NotADirectoryError,PermissionError):pass
    for root in roots(home,scope,running() if active is None else active):visit(root,tuple(root.split("/")))
    return rows

def signature(rows):
    h=hashlib.sha256()
    for root,path,s in rows:
        h.update(ascii((path,s.st_dev,s.st_ino,s.st_mode,s.st_size,s.st_ctime_ns)).encode())
    return h.hexdigest()

def remove(home,rows,cutoff=None):
    removed=0
    for root,path,prior in rows:
        try:
            with folder(home,path[:-1]) as fd:
                now=os.stat(path[-1],dir_fd=fd,follow_symlinks=False)
                if cutoff is not None and max(now.st_atime,now.st_mtime)>=cutoff:continue
                if not os.path.samestat(now,prior) or now.st_uid!=os.getuid():continue
                if stat.S_ISDIR(now.st_mode) and root==TRASH:os.rmdir(path[-1],dir_fd=fd)
                elif stat.S_ISREG(now.st_mode) and now.st_nlink==1 and now.st_ctime_ns==prior.st_ctime_ns:
                    os.unlink(path[-1],dir_fd=fd)
                else:continue
                removed+=1
        except OSError:continue
    return removed

def automatic(home):
    try:
        path=SERVICES.split("/")
        with folder(home,path[:-1]) as parent:
            with os.fdopen(os.open(path[-1],os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=parent),"rb") as f:
                s=os.fstat(f.fileno())
                if not stat.S_ISREG(s.st_mode) or s.st_uid!=os.getuid() or s.st_size>262144:return 0
                if plistlib.loads(f.read(262145))["values"].get("autoClearCaches") is not True:return 0
        cutoff=time.time()-MONTH
        return remove(home,scan(home,"caches",cutoff),cutoff)
    except (OSError,ValueError,AttributeError,TypeError,KeyError,plistlib.InvalidFileException):return 0

def size(n):
    return f"{n/1e9:.2f} GB" if n>=1e9 else f"{n/1e6:.2f} MB" if n>=1e6 else f"{n:,} B"

def review(home,scope):
    print("Nautica OS   /   Review "+SCOPES[scope]+"\n\nOnly this account. Links and mounted folders are skipped.")
    if scope!="trash":print("Close browsers first. Active browser caches are excluded.")
    rows=scan(home,scope)
    if not rows:
        print("No eligible files. Nothing changed.")
        return 0
    totals={}
    for root,path,s in rows:
        target=home/root
        if root==TRASH:target/=path[len(root.split("/"))]
        totals[target]=totals.get(target,0)+s.st_blocks*512
    for path,n in totals.items():print(f"  {size(n):>12}  {ascii(str(path))}")
    print(f"\n{len(rows):,} entries · {size(sum(totals.values()))} on disk")
    print("Permanent deletion. No backup. Enter LIST for every path.")
    while True:
        answer=input("Enter DELETE to request Pacific Admin approval, or Return to cancel: ")
        if answer!="LIST":break
        for _,path,s in rows:print(f"{size(s.st_blocks*512):>12}  {ascii(str(home.joinpath(*path)))}")
    if answer!="DELETE":
        print("Cancelled. Nothing changed.")
        return 0
    if home!=Path(pwd.getpwuid(os.getuid()).pw_dir) or os.getenv("PACIFIC_TEST")=="1":
        print("Cleanup is unavailable in a test account.")
        return 1
    why=f"Permanently remove {len(rows)} reviewed entries from your {SCOPES[scope]} ({size(sum(totals.values()))}). No backup."
    result=subprocess.run(["/usr/bin/pacific-admin","--why",why,HELPER,"--approved",scope,signature(rows)])
    if result.returncode==125:print("Pacific Admin is unavailable. Try again after signing in.")
    elif result.returncode not in (0,126,3):print("Cleanup failed. Review the list again.")
    return result.returncode

def apply(home,scope,expected):
    rows=scan(home,scope)
    if not rows or signature(rows)!=expected:
        print("The selection changed. Review it again. Nothing removed.")
        return 3
    count=remove(home,rows)
    print(f"Removed {count:,} of {len(rows):,} entries.")
    if count!=len(rows):
        print("Some entries changed, are protected or are not empty.")
        return 3
    return 0

def main(args):
    if os.geteuid()==0:
        if len(args)!=3 or args[0]!="--approved" or __file__!=HELPER:return 1
        user=pwd.getpwuid(int(os.environ["SUDO_UID"]))
        if not user.pw_uid:return 1
        # Pacific Admin authorizes one snapshot. All paths are traversed as its owner.
        os.setgroups([])
        os.setgid(user.pw_gid)
        os.setuid(user.pw_uid)
        return apply(Path(user.pw_dir),args[1],args[2])
    if len(args)!=1 or args[0] not in SCOPES or not sys.stdin.isatty():return 1
    return review(Path.home(),args[0])

if __name__=="__main__":
    try:sys.exit(main(sys.argv[1:]))
    except (EOFError,KeyboardInterrupt):print("\nStopped.");sys.exit(1)
    except (KeyError,OSError,ValueError) as e:print("Review unavailable.",ascii(str(e)));sys.exit(1)
