#!/usr/bin/python3 -I
"""Inspect apps and review local Trash actions. Only the installed helper changes system packages."""
from pathlib import Path
import configparser,fcntl,grp,hashlib,json,os,pwd,re,secrets,shlex,stat,subprocess,sys,tempfile

CONFIG=Path("/etc/pacman.conf")
BACKUP=Path("/etc/pacman.conf.nautica-backup")
HELPER=Path("/usr/lib/pacific-native/app_management.py")
ADMIN=Path("/usr/bin/pacific-admin")
MIRROR="https://fastly.mirror.pkgbuild.com/$repo/os/$arch"
ENV={"PATH":"/usr/bin","LC_ALL":"C"}
PROTECTED={"pacman","glibc","base","systemd","linux","bash","sudo","polkit","networkmanager","gnome-calculator",
           "labwc","sway","gnome-shell","gnome-session","plasma-desktop","plasma-workspace","sddm","gdm","lightdm",
           "foot","steam","dbus","pipewire","wireplumber","accountsservice","shadow","util-linux","python","curl","openssl"}
NAME=r"[a-zA-Z0-9_][a-zA-Z0-9.@+_-]{0,149}"


def read(*cmd):
    p=subprocess.run(["/usr/bin/"+cmd[0],*cmd[1:]],stdin=subprocess.DEVNULL,capture_output=True,env=ENV,timeout=12)
    if p.returncode or p.stderr or len(p.stdout)>8388608:raise ValueError
    return p.stdout.decode().strip()


def fields(s):
    return {k.strip():v.strip() for line in s.splitlines() if not line.startswith(" ") and " : " in line for k,v in [line.split(" : ",1)]}


def eligible(details,plan,files):
    pkg=details.get("Name","")
    version=details.get("Version","")
    if (not re.fullmatch(NAME,pkg) or not version or pkg in PROTECTED or pkg.startswith(("pacific","nautica","linux-","lib","systemd-"))
        or details.get("Required By")!="None" or details.get("Install Reason")!="Explicitly installed"
        or {"base","base-devel","xorg","plasma","cosmic"} & set(details.get("Groups","").split())
        or plan!=[pkg+" "+version]):return False
    return not any(f.lstrip("/").startswith(("etc/pam.d/","etc/sudoers","etc/pacman","boot/","usr/lib/modules/",
        "usr/lib/systemd/system/","usr/share/wayland-sessions/","usr/share/xsessions/","usr/lib/security/","usr/bin/pacman")) for f in files)


def author(launcher):
    from defusedxml.ElementTree import fromstring
    for suffix in (".metainfo.xml",".appdata.xml"):
        path=Path("/usr/share/metainfo")/(launcher+suffix)
        if path.is_file() and path.stat().st_size<2**20:
            try:
                root=fromstring(path.read_bytes())
                for key in ("developer/name","developer_name"):
                    if name:=root.findtext(key):return name.strip()
            except (OSError,ValueError,SyntaxError):pass
    return "Not published"


def packaged_program(program,pkg):
    # Some desktop files run the package binary directly, others use its /usr/bin launcher.
    if not re.fullmatch(r"(?:/usr/bin/|/usr/lib/"+re.escape(pkg)+r"/)?[a-zA-Z0-9_][a-zA-Z0-9_.+-]*",program):
        return False
    path=program if program.startswith("/") else "/usr/bin/"+program
    return read("pacman","-Qqo","--",path)==pkg


def inspect_package(launcher):
    if not re.fullmatch(NAME,launcher):raise ValueError
    path=Path("/usr/share/applications")/(launcher+".desktop")
    if path.is_symlink() or not path.is_file() or path.stat().st_size>262144:raise ValueError
    pkg=read("pacman","-Qqo","--",str(path))
    if not re.fullmatch(NAME,pkg):raise ValueError
    info=fields(read("pacman","-Qi","--",pkg))
    if info.get("Name")!=pkg:raise ValueError
    try:source=fields(read("pacman","-Si","--",pkg))
    except ValueError:source={}
    meta={"Developer":author(launcher),"Package":pkg,"Installed version":info["Version"],
          "Repository version":source.get("Version","Not in local index"),"Source":source.get("Repository","Local package"),
          "Installed or updated":info.get("Install Date"),"Built":info.get("Build Date"),"Disk space":info.get("Installed Size"),
          "Architecture":info.get("Architecture"),"License":info.get("Licenses"),"Packager":info.get("Packager","").split("<")[0].strip(),
          "Validated by":info.get("Validated By"),"Required by":info.get("Required By"),"Description":info.get("Description")}
    try:
        parser=configparser.ConfigParser(interpolation=None,strict=False)
        parser.read(path)
        entry=parser["Desktop Entry"]
        program=shlex.split(entry["Exec"])[0]
        if (source.get("Repository")!="extra" or entry.get("Type")!="Application" or entry.get("Terminal","false")!="false"
            or {"System","Settings","Core","DesktopSettings","PackageManager"} & set(entry.get("Categories","").split(";"))
            or not packaged_program(program,pkg)
            or not eligible(info,read("pacman","-R","--print-format","%n %v","--",pkg).splitlines(),
                            read("pacman","-Qlq","--",pkg).splitlines())):return meta,None
        return meta,(pkg,info["Version"])
    except (ValueError,KeyError,IndexError,configparser.Error):return meta,None


def remove(launcher,pkg,version):
    if inspect_package(launcher)[1]!=(pkg,version):raise ValueError
    # Keep pacman's own final question. Never recurse, skip dependencies or delete user data.
    return subprocess.run(["/usr/bin/pacman","-R","--",pkg],env=ENV,cwd="/").returncode


def digest(data):return hashlib.sha256(data).hexdigest()
def repos(path):return read("pacman-conf","--config",str(path),"--repo-list").splitlines()


def validate(path):
    names=repos(path)
    if names not in (["core","extra"],["core","extra","multilib"]):raise ValueError
    def get(*args):return read("pacman-conf","--config",str(path),*args).splitlines()
    global_policy=get("SigLevel")
    for name in names:
        policy=get("-r",name,"SigLevel") or global_policy
        servers=get("-r",name,"Server")
        if (not {"PackageRequired","PackageTrustedOnly"}<=set(policy) or not servers or
                any(not s.startswith("https://") for s in servers)):raise ValueError


def multilib_unused():
    packages=set(read("pacman","-Slq","multilib").splitlines())
    return bool(packages) and packages.isdisjoint(read("pacman","-Qq").splitlines())


def edited(before,action):
    lines=before.decode().splitlines(keepends=True)
    if action=="mirror":
        section=""
        changed=0
        for i,line in enumerate(lines):
            if line.startswith("["):section=line.strip()
            if section in ("[core]","[extra]","[multilib]") and re.match(r"^\s*(Server|Include)\s*=",line):
                lines[i]="Server = "+MIRROR+"\n" if section else ""
                changed+=1
                section=""
        if not changed:raise ValueError
        return "".join(lines).encode()
    if action not in ("enable","disable"):raise ValueError
    prefix="#" if action=="enable" else ""
    controls=[i for i,line in enumerate(lines) if line.strip()==prefix+"[multilib]"]
    if not controls and action=="enable":return before+b"\n[multilib]\nServer = "+MIRROR.encode()+b"\n"
    if len(controls)!=1:raise ValueError
    i=controls[0]
    if i+1>=len(lines) or lines[i+1].strip() not in (prefix+"Include = /etc/pacman.d/mirrorlist",prefix+"Server = "+MIRROR):raise ValueError
    for j in (i,i+1):
        lines[j]=lines[j].lstrip()[1:] if prefix else "#"+lines[j]
    return "".join(lines).encode()


def safe_file(path):
    st=path.lstat()
    if not stat.S_ISREG(st.st_mode) or st.st_nlink!=1 or st.st_uid!=os.geteuid() or st.st_mode&0o022 or st.st_size>1048576:
        raise ValueError
    return path.read_bytes()


def configure(path,backup,action,expected):
    old=safe_file(path)
    if digest(old)!=expected:raise ValueError
    validate(path)
    if action=="restore":
        header,after=safe_file(backup).split(b"\n",1)
        if header.decode()!=digest(old)+" "+digest(after):raise ValueError
    else:
        after=edited(old,action)
    if after==old:raise ValueError
    with tempfile.TemporaryDirectory(dir=path.parent,prefix=".nautica-") as folder:
        def stage(name,data,mode):
            f=Path(folder)/name
            with f.open("xb") as stream:
                os.fchmod(stream.fileno(),mode)
                stream.write(data);stream.flush();os.fsync(stream.fileno())
            return f
        new=stage("pacman.conf",after,stat.S_IMODE(path.stat().st_mode))
        validate(new)
        if action=="mirror":
            for repo in repos(new):
                if read("pacman-conf","--config",str(new),"-r",repo,"Server").splitlines()!=[MIRROR.replace("$repo",repo).replace("$arch","x86_64")]:
                    raise ValueError
        if "multilib" in repos(path) and "multilib" not in repos(new) and not multilib_unused():raise ValueError
        if safe_file(path)!=old:raise ValueError
        saved=stage("previous",(digest(after)+" "+digest(old)+"\n").encode()+old,0o600)
        os.replace(saved,backup)
        os.replace(new,path)
        fd=os.open(path.parent,os.O_DIRECTORY)
        try:os.fsync(fd)
        finally:os.close(fd)


def elevated(args):
    if os.geteuid()!=0 or Path(__file__)!=HELPER or HELPER.stat().st_uid or HELPER.stat().st_mode&0o022:return 1
    person=pwd.getpwuid(int(os.environ["SUDO_UID"]))
    if grp.getgrnam("wheel").gr_gid not in os.getgrouplist(person.pw_name,person.pw_gid):return 1
    with open("/run/nautica-packages.lock","a") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        if Path("/var/lib/pacman/db.lck").exists():return 1
        if len(args)==4 and args[0]=="remove":return remove(*args[1:])
        if len(args)!=2:return 1
        configure(CONFIG,BACKUP,*args)
        return 0


if __name__=="__main__":
    try:sys.exit(elevated(sys.argv[1:]))
    except (OSError,ValueError,KeyError,subprocess.SubprocessError):sys.exit(1)


def approve(args,why,stopped):
    from host.core import access
    if os.getenv("PACIFIC_TEST")=="1" or stopped():return "Test desktop. Nothing changed."
    if not access.admin() or not ADMIN.is_file() or not HELPER.is_file():return "An administrator and Pacific Admin are required."
    cmd=[str(ADMIN),"--why",why,str(HELPER),*args]
    if args[0]=="remove":
        cmd=["/usr/bin/foot","--config=/dev/null","--title=Review package removal",*cmd]
    env={**ENV,**{k:os.environ[k] for k in ("HOME","XDG_RUNTIME_DIR","WAYLAND_DISPLAY") if k in os.environ}}
    result=subprocess.run(cmd,cwd="/",env=env,timeout=240,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    return "Change completed." if not result.returncode else "Cancelled or unavailable. Check the current state."


def bundle_metadata(app):
    import plistlib,datetime
    for word in app.argv:
        path=Path(word)
        if path.parent.name in ("Linux","MacOS") and path.parent.parent.name=="Contents":
            path=path.parents[2]
        if path.is_absolute() and path.suffix==".app" and not path.is_symlink():
            file=path/"Contents/Info.plist"
            if file.is_file() and not file.is_symlink() and file.stat().st_size<=262144:
                try:
                    meta=plistlib.loads(file.read_bytes())
                    return {"Source":"Local app bundle","Developer":meta.get("CFBundleDeveloperName") or "Not published",
                            "Version":meta.get("CFBundleShortVersionString") or meta.get("CFBundleVersion") or "Not published",
                            "Build":meta.get("CFBundleVersion"),"Bundle identifier":meta.get("CFBundleIdentifier"),
                            "Bundle modified":datetime.date.fromtimestamp(path.stat().st_mtime).isoformat()}
                except (ValueError,plistlib.InvalidFileException,AttributeError):pass
    return {"Source":"Local or external launcher","Developer":"Not published","Version":"Not published"}


class Review:
    def __init__(self):
        self.pending={}
        self.deadline=0

    def handle(self,apps,verb,key,stopped):
        import time
        from host.apps import shared_apps,own_apps
        from host.core.registry import REGISTRY,Kind
        import plistlib
        msg=""
        if verb=="applyPackage":
            pending,self.pending=self.pending,{}
            if key not in pending or time.monotonic()>self.deadline:raise ValueError
            key,args,why=pending[key]
            if apps.busy(key):raise ValueError
            if args[0]=="trash":
                own_apps.uninstall(apps,key,args[1],args[2],stopped)
                return "trashed"
            msg=approve(args,why,stopped)
            if args[0]=="remove":
                apps.look(icons=True)
                if msg=="Change completed.":
                    if args[2] not in read("pacman","-Qq").splitlines():return "managed\t"+msg
                    msg="The package is still installed."
        self.pending={}
        self.deadline=time.monotonic()+120
        details={}
        buttons=[]
        if key=="repositories":
            path=CONFIG
            state=digest(path.read_bytes())
            active=repos(path)
            for repo in active:
                servers=read("pacman-conf","--config",str(path),"-r",repo,"Server").splitlines()
                details[repo]=("Arch Fastly · HTTPS" if len(servers)==1 and servers[0].startswith("https://fastly.mirror.pkgbuild.com/")
                               else str(len(servers))+" servers · "+("HTTPS" if servers and all(s.startswith("https://") for s in servers) else "Check transport"))
            details["Backup"]="Available" if BACKUP.is_file() else "Created on first change"
            try:validate(path)
            except ValueError:details["Read only"]="Check repository sources and signature policy"
            else:
                details["Package signatures"]="Required · trusted keys"
                if any(details[r]!="Arch Fastly · HTTPS" for r in active):
                    buttons.append(("Use Arch Fastly","Use Arch’s HTTPS mirror for enabled stable repositories?",["mirror",state]))
                if "multilib" not in active:
                    buttons.append(("Enable multilib","Enable the official 32-bit repository?",["enable",state]))
                else:
                    try:unused=multilib_unused()
                    except ValueError:unused=False
                    if unused:buttons.append(("Disable multilib","Disable the unused 32-bit repository?",["disable",state]))
                    else:details["multilib protection"]="Installed packages or unknown usage"
                if BACKUP.is_file():
                    buttons.append(("Restore Backup","Restore the previous verified pacman configuration?",["restore",state]))
        elif key in REGISTRY and REGISTRY[key].kind==Kind.NATIVE:
            info=plistlib.loads((Path(__file__).resolve().parents[2]/"Info.plist").read_bytes())
            details={"Source":"Nautica OS Native","Version":info["CFBundleShortVersionString"],"Build":info["CFBundleVersion"],
                     "Uninstall":"Built into the desktop"}
        else:
            app=apps.shared.get(key)
            launcher=app.launcher if app else shared_apps.NAMED.get(key,"")
            plan=own_apps.removal_plan(apps,key)
            if key=="citrix":app=shared_apps.Shared(launcher,"Citrix Desk",(str(apps.home/"Applications/Citrix Desk.app"),),str(apps.home))
            try:
                if plan:raise ValueError
                details,removal=inspect_package(launcher)
                # A user launcher must never nominate an unrelated installed package.
                if app and (launcher+".desktop" in {p.name for p in (apps.home/".local/share/applications").glob("*.desktop")}
                        or not packaged_program(app.argv[0],details["Package"])):
                    removal=None
            except (ValueError,OSError,KeyError):
                details=bundle_metadata(app) if app else {"Source":"Built-in or compatibility tool"}
                removal=None
            if plan:
                original,copy=plan
                details["Installation"]="Applications and Native copy" if original and copy else "Applications" if original else "Native copy"
                if apps.busy(key):
                    details["Uninstall"]="Quit this app and refresh"
                else:
                    if original:
                        what=" and its Native copy" if copy else ""
                        buttons.append(("Uninstall…",f"Move {original[0][0].name}{what} to Trash? Your documents and settings stay in place.",["trash",plan,False]))
                    if copy:
                        buttons.append(("Remove Copy…","Move only the Native copy to Trash? The original app and your files stay in place.",["trash",plan,True]))
            elif removal and not apps.busy(key):
                pkg,version=removal
                buttons.append(("Uninstall…",f"Remove {pkg} {version} for every user? Pacman will ask again. Personal files stay in place.",["remove",launcher,pkg,version]))
            else:
                required=details.get("Required by")
                details["Uninstall"]=("Quit this app and refresh" if removal else "Required by "+required if required and required!="None" else "Protected or externally managed")
        if details.get("Source")=="Nautica OS Native" or details.get("Package") in ("pacific-browser","pacific-shell","pacific-native"):
            from host.core.safety import bounded_file
            try:details["Developer"]=bounded_file(apps.home/".config/pacific/developer",512).decode().strip()
            except (OSError,ValueError):details.setdefault("Developer","Nautica OS")
        def clean(v):return " ".join(str(v).split())[:160]
        rows=["review\t"+key]
        if msg:rows.append("detail\tResult\t"+msg)
        rows.extend("detail\t"+clean(k)+"\t"+clean(v) for k,v in details.items() if v)
        for title,why,args in buttons:
            token=secrets.token_hex(12)
            self.pending[token]=key,args,why
            kind="trash" if args[0]=="trash" else "operation"
            rows.append("\t".join((kind,token,title,clean(why))))
        return "\n".join(rows)
