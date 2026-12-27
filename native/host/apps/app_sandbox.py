"""One private compositor and one mount namespace per external launch."""
from pathlib import Path
import hashlib,json,os,re,shlex,stat,sys
from xml.etree import ElementTree as ET
HERE=Path(__file__).resolve().parents[2]
if __name__=="__main__":sys.path.insert(0,str(HERE))
from host.core.safety import state_directory

def bundle_binary(p):
    linux=p/"Contents/Linux"/p.stem
    if linux.is_file():return linux
    found=[x for x in (p/"Contents/MacOS").glob("*") if x.is_file() and os.access(x,os.X_OK)]
    if len(found)!=1:raise PermissionError
    return found[0]

def stamp(key,argv,folder):
    items=[key,*argv,folder]
    for word in argv:
        if not word.startswith("/"):continue
        try:
            p=Path(word)
            if p.suffix==".app":p=bundle_binary(p)
            s=p.stat()
            items.append((s.st_dev,s.st_ino,s.st_size,s.st_ctime_ns))
        except OSError:items.append(None)
    return hashlib.sha256(json.dumps(items).encode()).hexdigest()

class Grants:
    def __init__(self):
        self.allowed={}

    def mode(self,key,current):
        if self.allowed.get(key,(None,))[0]!=current:self.allowed.pop(key,None)
        return self.allowed[key][1] if key in self.allowed else "isolated"

    def change(self,key,current,expected,mode):
        if not current or current!=expected or mode not in ("account","network","isolated"):raise PermissionError
        if mode=="isolated":self.allowed.pop(key,None)
        else:self.allowed[key]=current,mode

def private(home,key):
    fd=state_directory(home)
    parts=("app-homes",hashlib.sha256(key.encode()).hexdigest())
    try:
        for part in parts:
            try:os.mkdir(part,0o700,dir_fd=fd)
            except FileExistsError:pass
            child=os.open(part,os.O_DIRECTORY|os.O_NOFOLLOW|os.O_RDONLY,dir_fd=fd)
            os.close(fd);fd=child
            info=os.fstat(fd)
            if info.st_uid!=os.getuid() or info.st_mode&0o077:raise PermissionError
    finally:os.close(fd)
    return str(home/".local/state/pacific-native"/parts[0]/parts[1])

def application(home,argv,runtime):
    # Only this bundle or executable is mounted. Never expose a parent search path.
    for word in argv:
        if not word.startswith("/"):continue
        p=Path(word)
        if p.suffix==".app" and (p.is_relative_to(home) or p.is_relative_to(runtime)):
            if ".." in p.parts or p.resolve()!=p or not p.is_dir():raise PermissionError
            binary=bundle_binary(p)
            if binary.resolve()!=binary:raise PermissionError
            return ["/application/"+str(binary.relative_to(p)),*argv[argv.index(word)+1:]],str(p)
    p=Path(argv[0])
    if not p.is_absolute() or ".." in p.parts:raise PermissionError
    if p.is_relative_to("/usr"):return list(argv),""
    if not p.is_file() or p.resolve()!=p:raise PermissionError
    copies=home/".local/share/pacific-native-apps"
    if p.is_relative_to(copies):
        parts=p.relative_to(copies).parts
        if len(parts)<4 or parts[1]!="files":raise PermissionError
        bundle=copies.joinpath(*parts[:3])
        return ["/application/"+str(p.relative_to(bundle)),*argv[1:]],str(bundle)
    return ["/application",*argv[1:]],str(p)

def prepare(home,key,name,argv,mode,runtime,display,target=None):
    if mode not in ("isolated","network"):raise PermissionError
    args,bundle=application(home,argv,runtime)
    plan=dict(args=args,bundle=bundle,store=private(home,key),network=mode=="network")
    if target is not None:
        if isinstance(target,Path):
            st=target.lstat()
            if not (stat.S_ISDIR(st.st_mode) or stat.S_ISREG(st.st_mode) and st.st_nlink==1):raise PermissionError
            plan["selection"]=(str(target),st.st_dev,st.st_ino)
            args.append("/selected/"+target.name)
        else:args.append(target)
    root=Path(runtime)
    for filename,data in {"passwd":f"app:x:{os.getuid()}:{os.getgid()}:Application:/home/app:/usr/bin/nologin\n",
                          "group":f"app:x:{os.getgid()}:\n","hosts":"127.0.0.1 localhost\n::1 localhost\n"}.items():
        (root/filename).write_text(data)
    # GTK apps with a toolbar of their own keep it, without window buttons.
    (root/"gtk.ini").write_text("[Settings]\ngtk-decoration-layout=:\n")
    (root/"plan.json").write_text(json.dumps(plan))
    env=dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=str(root),XDG_RUNTIME_DIR=str(root),
             XDG_DATA_DIRS=str(HERE/"share")+":/usr/share",WAYLAND_DISPLAY=display,WLR_BACKENDS="wayland",
             WLR_WL_OUTPUTS="1",WLR_RENDERER="pixman",WLR_NO_HARDWARE_CURSORS="1")
    # Windows uses the same base theme but places each program independently.
    config=ET.parse(HERE/"labwc-windows/rc.xml")
    rule=ET.SubElement(config.find("windowRules"),"windowRule",identifier="*",matchOnce="true",type="normal")
    ET.SubElement(rule,"action",name="Maximize")
    # The main window fills this display, whose own frame already has the title bar. Later windows float and keep a frame.
    config.find("theme/maximizedDecoration").text="none"
    config.write(root/"rc.xml")
    # No launcher-controlled data is ever a session command.
    return ["/usr/bin/labwc","-C",str(root),"-s","/usr/bin/swaybg -c '#e5e8ee'","-t","Nautica · "+name[:60],
            "-S",shlex.join(["/usr/bin/python3","-IB",str(HERE/"host/apps/app_sandbox.py")])],env

def command(root,plan,wayland,x11):
    given=Path(wayland)
    if given.is_absolute() or given.name!=wayland or not (root/given).is_socket():raise PermissionError
    # These installed Chromium and Electron applications sandbox their renderers in nested user namespaces.
    # Our outer namespaces and grants still apply. Neither guest has a GPU device.
    program,*rest=plan["args"]
    chromium=program in ("/usr/bin/chromium","/usr/lib/chromium/chromium")
    pacific=program in ("/usr/bin/pacific-browser","/usr/lib/pacific-browser/PacificBrowser")
    code=program in ("/usr/bin/code-oss","/usr/bin/code")
    claude=program=="/usr/bin/claude-desktop"
    nested=[] if chromium or pacific or code or claude else ["--disable-userns"]
    args=["/usr/bin/bwrap","--unshare-all","--unshare-user",*nested,"--die-with-parent","--new-session","--cap-drop","ALL","--clearenv",
          "--ro-bind","/usr","/usr","--symlink","usr/bin","/bin","--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64",
          "--proc","/proc","--dev","/dev","--size","536870912","--tmpfs","/tmp","--perms","0700","--dir","/run/app",
          "--ro-bind",str(root/given),"/run/app/wayland-0","--bind",plan["store"],"/home/app","--chdir","/home/app",
          "--ro-bind",str(HERE/"guest.conf"),"/run/bus.conf","--hostname","isolated"]
    env=dict(HOME="/home/app",USER="app",LOGNAME="app",PATH="/usr/bin",LANG="C.UTF-8",XDG_RUNTIME_DIR="/run/app",
             WAYLAND_DISPLAY="wayland-0",XDG_SESSION_TYPE="wayland",LIBGL_ALWAYS_SOFTWARE="1",MOZ_ENABLE_WAYLAND="1",
             GTK_USE_PORTAL="0",PACIFIC_FRAMED="1",NO_AT_BRIDGE="1",QT_QPA_PLATFORM="wayland;xcb")
    if chromium or claude:rest.insert(0,"--disable-gpu")
    # The Code launcher normally exits once it has handed off to Electron.
    if code:rest[:0]=["--wait","--disable-gpu","--ozone-platform=wayland"]
    if program=="/usr/bin/blender":
        # The Arch build links these runtimes even for software rendering. Expose just
        # the system libraries ld.so looks up, without user data, GPU nodes or a toolkit tree.
        for folder,patterns in (("rocm/lib",("libhiprt*.so*",)),("cuda/lib64",("libOpenCL.so*",)),
                                ("intel/oneapi/compiler/latest/lib",("libsycl.so*","libsvml.so*","libirng.so*","libimf.so*","libintlc.so*"))):
            for pattern in patterns:
                for lib in Path("/opt",folder).glob(pattern):
                    real=lib.resolve()
                    if real.is_relative_to("/opt/"+folder.split("/")[0]) and real.is_file() and real.stat().st_uid==0 and not real.stat().st_mode&0o022:
                        args+=["--ro-bind",str(real),str(lib)]
    if pacific:env["PACIFICWEB_SWITCHES"]="disable-gpu"
    if plan["bundle"]:args+=["--ro-bind",plan["bundle"],"/application"]
    if "selection" in plan:
        name,dev,ino=plan["selection"]
        fd=os.open(name,os.O_NOFOLLOW|os.O_PATH)
        s=os.fstat(fd)
        if (s.st_dev,s.st_ino)!=(dev,ino):raise PermissionError
        os.set_inheritable(fd,True)
        args+=["--ro-bind-fd",str(fd),"/selected/"+Path(name).name]
    if re.fullmatch(r":[0-9]{1,5}",x11):
        socket="/tmp/.X11-unix/X"+x11[1:]
        if Path(socket).is_socket():
            args+=["--ro-bind",socket,socket];env["DISPLAY"]="unix:"+socket
    for name in ("passwd","group","hosts"):args+=["--ro-bind",str(root/name),"/etc/"+name]
    for version in ("3.0","4.0"):args+=["--ro-bind",str(root/"gtk.ini"),f"/etc/gtk-{version}/settings.ini"]
    for name in ("fonts","ld.so.cache","localtime",*(("resolv.conf","ssl","ca-certificates","nsswitch.conf","gai.conf","services") if plan["network"] else ())):
        p=Path("/etc")/name
        if p.exists():args+=["--ro-bind",str(p.resolve()),str(p)]
    launch=["/usr/bin/dbus-run-session","--config-file=/run/bus.conf","--",program,*rest]
    if plan["network"]:
        from host.apps.windows_service import listening
        args+=["--share-net","--ro-bind",str(HERE/"host/apps/windows_inside.py"),"/run/wall.py"]
        launch=["/usr/bin/python3","-IB","-c",
                "import runpy,sys,os;guard=runpy.run_path('/run/wall.py')['wall'];guard(set(map(int,sys.argv[1].split(',')))) or sys.exit(126);os.execv(sys.argv[2],sys.argv[2:])",
                ",".join(map(str,sorted(listening()))),*launch]
    for k,v in env.items():args+=["--setenv",k,v]
    return args+["--",*launch]

if __name__=="__main__":
    root=Path(os.environ["XDG_RUNTIME_DIR"])
    plan=json.loads((root/"plan.json").read_text())
    argv=command(root,plan,os.environ["WAYLAND_DISPLAY"],os.getenv("DISPLAY",""))
    pid=os.fork()
    if not pid:os.execve(argv[0],argv,{"PATH":"/usr/bin"})
    _,status=os.waitpid(pid,0)
    if status==0:
        try:(root/"success").touch()
        except FileNotFoundError:pass  # Parent already closed the private display.
