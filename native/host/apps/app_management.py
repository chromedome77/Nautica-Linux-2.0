#!/usr/bin/python3 -I
"""Inspect apps and review local Trash actions. Only the installed helper changes system packages."""
from pathlib import Path
import configparser,fcntl,fnmatch,grp,hashlib,json,os,pwd,re,secrets,shlex,stat,subprocess,sys,tempfile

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


def package_details(pkg):
    if not re.fullmatch(NAME,pkg):raise ValueError
    info=fields(read("pacman","-Qi","--",pkg))
    if info.get("Name")!=pkg:raise ValueError
    try:source=fields(read("pacman","-Si","--",pkg).split("\n\n",1)[0])
    except ValueError:source={}
    meta={"Package":pkg,"Installed version":info["Version"],
          "Repository version":source.get("Version","Not in local index"),"Source":source.get("Repository","Local package"),
          "Installed or updated":info.get("Install Date"),"Built":info.get("Build Date"),"Disk space":info.get("Installed Size"),
          "Architecture":info.get("Architecture"),"License":info.get("Licenses"),"Packager":info.get("Packager","").split("<")[0].strip(),
          "Validated by":info.get("Validated By"),"Required by":info.get("Required By"),"Description":info.get("Description")}
    return meta,info


def inspect_package(launcher):
    if not re.fullmatch(NAME,launcher):raise ValueError
    path=Path("/usr/share/applications")/(launcher+".desktop")
    if path.is_symlink() or not path.is_file() or path.stat().st_size>262144:raise ValueError
    pkg=read("pacman","-Qqo","--",str(path))
    if not re.fullmatch(NAME,pkg):raise ValueError
    meta,info=package_details(pkg)
    meta["Developer"]=author(launcher)
    try:
        parser=configparser.ConfigParser(interpolation=None,strict=False)
        parser.read(path)
        entry=parser["Desktop Entry"]
        program=shlex.split(entry["Exec"])[0]
        if (not application_source(meta["Source"]) or entry.get("Type")!="Application" or entry.get("Terminal","false")!="false"
            or {"System","Settings","Core","DesktopSettings","PackageManager"} & set(entry.get("Categories","").split(";"))
            or not packaged_program(program,pkg)
            or not eligible(info,read("pacman","-R","--print-format","%n %v","--",pkg).splitlines(),
                            read("pacman","-Qlq","--",pkg).splitlines())):return meta,None
        return meta,(pkg,info["Version"])
    except (ValueError,KeyError,IndexError,configparser.Error):return meta,None


def launchers(pkg):
    files=read("pacman","-Qlq","--",pkg).splitlines()
    return {Path(f).stem for f in files if f.endswith(".desktop") and Path(f).parent==Path("/usr/share/applications")}


def inspect_by_name(pkg):
    if not re.fullmatch(NAME,pkg):raise ValueError
    meta,_=package_details(pkg)
    if meta["Source"] in ("core","multilib","Local package"):return meta,None,""
    for launcher in sorted(launchers(pkg),key=lambda s:(len(s),s))[:12]:
        try:details,plan=inspect_package(launcher)
        except (ValueError,OSError):continue
        if plan==(pkg,meta["Installed version"]):return details,plan,launcher
    return meta,None,""


def remove(launcher,pkg,version):
    if inspect_package(launcher)[1]!=(pkg,version):raise ValueError
    # Keep pacman's own final question. Never recurse, skip dependencies or delete user data.
    return subprocess.run(["/usr/bin/pacman","-R","--",pkg],env=ENV,cwd="/").returncode


def digest(data):return hashlib.sha256(data).hexdigest()
def repos(path):return read("pacman-conf","--config",str(path),"--repo-list").splitlines()


STABLE=("core","extra","multilib")


def optional(name):
    return (re.fullmatch(NAME,name) and name not in (*STABLE,"options","testing","staging","community")
            and not name.endswith(("-testing","-staging")))


def application_source(name):
    if name=="extra":return True
    return bool(optional(name) and name in validate(CONFIG,custom=True))


def validate(path,custom=False):
    names=repos(path)
    stable=[name for name in names if name in STABLE]
    if stable not in (["core","extra"],["core","extra","multilib"]):raise ValueError
    if len(names)!=len(set(names)) or len(names)>32:raise ValueError
    if any(name not in STABLE and not (custom and optional(name)) for name in names):raise ValueError
    def get(*args):return read("pacman-conf","--config",str(path),*args).splitlines()
    global_policy=get("SigLevel")
    for name in names:
        policy=get("-r",name,"SigLevel") or global_policy
        servers=get("-r",name,"Server")
        if (not {"PackageRequired","PackageTrustedOnly"}<=set(policy) or not servers or
                any(not s.startswith("https://") for s in servers)):raise ValueError
    return names


def multilib_unused():
    packages=set(read("pacman","-Slq","multilib").splitlines())
    return bool(packages) and packages.isdisjoint(read("pacman","-Qq").splitlines())


def paused(data):
    return [p.decode() for p in re.findall(rb"(?m)^# Nautica OS: paused updates\nIgnorePkg = ("+NAME.encode()+rb")\n",data)]


def ignored(path,pkg):
    rules=read("pacman-conf","--config",str(path),"IgnorePkg").splitlines()
    return any(fnmatch.fnmatchcase(pkg,rule) for rule in rules)


def hold(data,pkg,pause):
    if not re.fullmatch(NAME,pkg):raise ValueError
    tag=b"# Nautica OS: paused updates\nIgnorePkg = "+pkg.encode()+b"\n"
    if not pause:
        if paused(data).count(pkg)!=1:raise ValueError
        return data.replace(tag,b"",1)
    if pkg in paused(data):raise ValueError
    headers=list(re.finditer(rb"(?m)^[ \t]*\[options\][ \t]*\r?\n",data))
    if len(headers)!=1:raise ValueError
    i=headers[0].end()
    return data[:i]+tag+data[i:]


def drop_source(data,repo):
    if not optional(repo):raise ValueError
    # Only whole, directly declared sections. Never rewrite an included file.
    lines=data.splitlines(keepends=True)
    starts=[i for i,line in enumerate(lines) if line.strip()==b"["+repo.encode()+b"]"]
    if len(starts)!=1:raise ValueError
    start=starts[0]
    for i in range(start,len(lines)):
        line=lines[i].strip()
        if i>start and line.startswith(b"["):break
        if not line or line.startswith(b"#"):continue
        if i>start and not re.match(rb"(Server|CacheServer|Include|SigLevel|Usage)\s*=",line):raise ValueError
        lines[i]=b"# "+lines[i]
    return b"".join(lines)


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
    verb,_,target=action.partition(":")
    names=validate(path,custom=verb in ("drop","pause","resume","restore"))
    if verb=="drop":
        if target not in names:raise ValueError
        after=drop_source(old,target)
    elif verb=="pause":
        launcher,pkg,version=target.split(":",2)
        if inspect_package(launcher)[1]!=(pkg,version) or ignored(path,pkg):raise ValueError
        after=hold(old,pkg,True)
    elif verb=="resume":
        pkg=target
        after=hold(old,pkg,False)
    elif action=="restore":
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
        current=validate(new,custom=verb in ("drop","pause","resume","restore"))
        if verb=="drop" and current!=[r for r in names if r!=target]:raise ValueError
        if verb in ("pause","resume"):
            if current!=names or ignored(new,pkg)!=(verb=="pause"):raise ValueError
        if action=="mirror":
            for repo in repos(new):
                if read("pacman-conf","--config",str(new),"-r",repo,"Server").splitlines()!=[MIRROR.replace("$repo",repo).replace("$arch","x86_64")]:
                    raise ValueError
        if "multilib" in names and "multilib" not in current and not multilib_unused():raise ValueError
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


def running(apps,key,launcher,pkg):
    from host.apps import shared_apps
    if apps.busy(key):return True
    active={v for k,v in shared_apps.NAMED.items() if apps.busy(k)}
    active.update(app.launcher for k,app in apps.shared.items() if apps.busy(k))
    return launcher in active or bool(active and pkg and active.intersection(launchers(pkg)))


def repository_review(details,buttons):
    data=CONFIG.read_bytes()
    state=digest(data)
    active=repos(CONFIG)
    links=[("Paused updates",pkg) for pkg in sorted(set(paused(data)))]
    for repo in active:
        servers=read("pacman-conf","--config",str(CONFIG),"-r",repo,"Server").splitlines()
        details[repo]=("Arch Fastly · HTTPS" if len(servers)==1 and servers[0].startswith("https://fastly.mirror.pkgbuild.com/")
                       else ("1 server" if len(servers)==1 else str(len(servers))+" servers")+" · "+("HTTPS" if servers and all(s.startswith("https://") for s in servers) else "Check transport"))
    details["Backup"]="Available" if BACKUP.is_file() else "Created on first change"
    try:validate(CONFIG,custom=True)
    except ValueError:
        details["Read only"]="Check repository sources and signature policy"
        return links
    details["Package signatures"]="Required · trusted keys"
    other=[r for r in active if r not in STABLE]
    installed=None
    for repo in other:
        try:drop_source(data,repo)
        except ValueError:
            details[repo]+=" · managed externally"
            continue
        buttons.append(("Remove Repository…",f"Remove {repo} from system updates? Installed packages stay. They may miss security fixes. A backup will be saved.",["drop:"+repo,state]))
        try:
            if installed is None:installed=set(read("pacman","-Qeq").splitlines())
            packages=installed.intersection(read("pacman","-Slq","--",repo).splitlines())
            links.extend(("Available from "+repo,pkg) for pkg in sorted(packages) if re.fullmatch(NAME,pkg))
        except ValueError:details[repo]+=" · index unavailable"
    if not other:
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
        buttons.append(("Restore Backup","Restore all repository and package update settings from the previous configuration?",["restore",state]))
    return links


def package_actions(details,buttons,removal,launcher,busy):
    pkg=details.get("Package")
    if pkg:
        try:
            data=CONFIG.read_bytes()
            state=digest(data)
            managed=pkg in paused(data)
            external=ignored(CONFIG,pkg)
            validate(CONFIG,custom=True)
            if managed:
                details["Updates"]="Paused"
                buttons.append(("Resume Updates…",f"Allow {pkg} to update on the next system upgrade? This applies to all users.",["resume:"+pkg,state]))
            elif external:details["Updates"]="Excluded by pacman configuration"
            elif removal:
                details["Updates"]="Enabled"
                buttons.append(("Pause Updates…",f"Keep {pkg} installed and skip its system upgrades for all users? This can miss security fixes or break compatibility.",["pause:"+launcher+":"+pkg+":"+removal[1],state]))
        except (ValueError,OSError,subprocess.SubprocessError):
            details["Updates"]="Check pacman configuration"
    if details.get("Status")=="Not installed":return
    if removal and not busy:
        pkg,version=removal
        extra=" The update pause will remain." if details.get("Updates")=="Paused" else ""
        buttons.append(("Uninstall…",f"Remove {pkg} {version} for every user? Pacman will ask again. Personal files stay in place."+extra,["remove",launcher,pkg,version]))
    else:
        required=details.get("Required by")
        details["Uninstall"]=("Quit this app and refresh" if removal else "Required by "+required if required and required!="None" else "Protected or externally managed")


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
            if args[0]=="remove" and running(apps,key,args[1],args[2]):raise ValueError
            if args[0]=="trash":
                if apps.busy(key):raise ValueError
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
        links=[]
        if key=="repositories":
            links=repository_review(details,buttons)
        elif key.startswith("package:"):
            pkg=key[8:]
            if not re.fullmatch(NAME,pkg):raise ValueError
            try:details,removal,launcher=inspect_by_name(pkg)
            except ValueError:
                if pkg in read("pacman","-Qq").splitlines():raise
                details,removal,launcher={"Package":pkg,"Status":"Not installed"},None,""
            package_actions(details,buttons,removal,launcher,removal and running(apps,key,launcher,removal[0]))
        elif key in REGISTRY and REGISTRY[key].kind==Kind.NATIVE:
            info=plistlib.loads((Path(__file__).resolve().parents[2]/"Info.plist").read_bytes())
            details={"Source":"Nautica OS Native","Developer":info["CFBundleDeveloperName"],
                     "Version":info["CFBundleShortVersionString"],"Build":info["CFBundleVersion"],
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
            else:package_actions(details,buttons,removal,launcher,removal and running(apps,key,launcher,removal[0]))
        if details.get("Source")=="Nautica OS Native" or details.get("Package") in ("pacific-browser","pacific-shell","pacific-native"):
            from host.core.safety import bounded_file
            try:details["Developer"]=bounded_file(apps.home/".config/pacific/developer",512).decode().strip()
            except (OSError,ValueError):details.setdefault("Developer","Nautica OS")
        def clean(v):return " ".join(str(v).split())[:160]
        rows=["review\t"+key]
        if msg:rows.append("detail\tResult\t"+msg)
        rows.extend("detail\t"+clean(k)+"\t"+clean(v) for k,v in details.items() if v)
        rows.extend("package\t"+group+"\t"+pkg for group,pkg in links)
        for title,why,args in buttons:
            token=secrets.token_hex(12)
            self.pending[token]=key,args,why
            kind="trash" if args[0]=="trash" else args[0] if args[0].startswith("drop:") else "operation"
            rows.append("\t".join((kind,token,title,clean(why))))
        return "\n".join(rows)
