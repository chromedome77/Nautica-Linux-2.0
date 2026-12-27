"""Copy presentation values only. No commands, extension paths or app IDs cross into the broker."""
import json
from itertools import islice
from host.core import safety
import os
from pathlib import Path
import pwd
import re
import stat
import subprocess

BUILTINS = {"LumenOS-Wallpaper-Light.png":"Nautica OS Light",
            "LumenOS-Wallpaper-Dark.png":"Nautica OS Dark", "Pacific.png":"Nautica OS Coast"}


def label(text):
    return ''.join(c for c in str(text) if c.isprintable())[:144]


def settings(home):
    try:
        data = json.loads(safety.bounded_file(home/".config/pacific-shell/settings.json",131072))
        if isinstance(data,dict):
            return data
    except (ValueError,OSError,RecursionError):
        pass
    return {}


def art(home, assets, chosen):
    for name, title in BUILTINS.items():
        yield assets/name, title, "Nautica OS"
    root = home/"Pictures"/"Wallpapers"
    if chosen and chosen.is_file() and chosen.name not in BUILTINS:
        yield chosen, re.sub('[-_]+',' ',chosen.stem).title(), chosen.parent.name
    for directory in (root, Path('/usr/share/backgrounds')):
        if not directory.is_dir() or directory.is_symlink():
            continue
        for parent, dirs, paths in os.walk(directory):
            dirs[:] = sorted(d for d in dirs if not d.startswith("."))
            folder = Path(parent)
            group = folder.name if folder!=directory else ("Wallpapers" if directory==root else "System")
            try:
                credits=json.loads(safety.bounded_file(folder/'credits.json',131072))
            except (ValueError,OSError,RecursionError):
                credits={}
            for name in sorted(paths,key=str.casefold):
                if name.startswith(".") or folder/name==chosen:
                    continue
                info = credits.get(name,{}) if isinstance(credits,dict) else {}
                title=info.get("title") if isinstance(info,dict) else None
                if isinstance(title,str):
                    title=re.sub(r'^\d{3} ','',Path(title.removeprefix("File:")).stem.replace("_"," ")).split(" Photo by ")[0]
                else:
                    title=re.sub('[-_]+',' ',Path(name).stem).strip()
                    if title.islower():
                        title=title.title()
                yield folder/name,title,group


def appearance(home, assets, icon_preview=False, assistant=False):
    data=settings(home)
    args=[]
    rows=[]
    user="Guest" if os.getenv("PACIFIC_TEST")=="1" else pwd.getpwuid(os.getuid()).pw_name
    def put(key,*values):
        rows.append("\t".join(label(x) for x in (key,*values)))
    put("name",user)
    from host.core.access import icon_theme
    put("systemIconTheme",icon_theme())
    from host.ai.assistant_service import answerers
    put("installedModels",",".join(answerers()))
    if assistant:
        put("openAssistant",1)
    if icon_preview:
        put("openIcons",1)
    # Read only existing visual preferences. Never import GTK or a bus address.
    if Path("/usr/bin/dconf").is_file():
        try:
            result=safety.output(["/usr/bin/dconf","read","/org/gnome/desktop/interface/color-scheme"],
                 limit=4096,timeout=0.4,env={"HOME":str(home),"PATH":"/usr/bin",
                 "XDG_CONFIG_HOME":str(home/".config"),"DBUS_SESSION_BUS_ADDRESS":"unix:path=/run/no-bus"})
            if result.strip() in (b"'prefer-light'",b"'default'"):
                put("dark",0)
            accent=safety.output(["/usr/bin/dconf","read","/org/gnome/desktop/interface/accent-color"],
                 limit=4096,timeout=0.4,env={"HOME":str(home),"PATH":"/usr/bin",
                 "XDG_CONFIG_HOME":str(home/".config"),"DBUS_SESSION_BUS_ADDRESS":"unix:path=/run/no-bus"})
            put("accent",accent.decode(errors="ignore").strip().strip("'"))
        except (OSError,subprocess.SubprocessError):
            pass
    for key,default in dict(dock_size=52, dock_magnify=True, dock_hide=False,bar_background=True,
                            clock_24h=False,clock_day=True,clock_date=True,clock_ampm=True,clock_seconds=False,
                            notification_text=True,notification_buttons=True,date_notifications=False,
                            do_not_disturb=False,desktop_icons=True,desktop_icon_size=64).items():
        value=data.get(key)
        put(key,int(value if type(value)==type(default) else default))
    for key,default,allowed in (
        ("notification_size","regular",("small","regular","large")),
        ("notification_corner","top right",("top left","top right","bottom left","bottom right")),
        ("notification_seconds","0",("0","3","5","10","30","-1"))):
        value=str(data.get(key,default))
        put(key,value if value in allowed else default)
    hidden=data.get("bar_hidden",["Screenshot","Bluetooth"])
    if isinstance(hidden,list):
        put("hidden",*hidden[:8])
    order=data.get("bar_order",[])
    if isinstance(order,list):
        put("order",*[entry for entry in order if isinstance(entry,str)][:8])
    # Only reviewed views can occupy a saved slot. Pass no external identifiers to Swift.
    views={"local.pacific.TextEdit":"textedit","local.pacific.ImageCapture":"imagecapture","local.pacific.Preview":"preview","local.pacific.Stickies":"stickies","local.pacific.Finder":"files","pacific:apps":"launcher","local.pacific.Terminal":"terminal",
           "local.pacific.Calculator":"math","local.pacific.Pictures":"pictures","local.pacific.Settings":"settings"}
    dock=data.get("dock")
    if isinstance(dock,list):
        saved=list(dict.fromkeys(views[key] for key in dock if isinstance(key,str) and key in views))
        for key in ("files","launcher"):
            if key not in saved: saved.insert(0,key)
        put("pins",*saved)
    folder=home/"Desktop"
    if folder.is_dir() and not folder.is_symlink():
        for f in sorted(islice(folder.iterdir(),2048),key=lambda p:p.name.casefold())[:120]:
            if f.is_dir() and not f.is_symlink() and not f.name.startswith('.') and f.suffix.lower()!='.app':
                put("desktop",f.name)
    cpu=next((s.split(":",1)[1].strip() for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name')),'')
    put("cpu",re.sub(r'\((?:R|TM|C)\)|®|™','',cpu))
    mem=int(Path('/proc/meminfo').read_text().split()[1])
    put("ram",((mem+8388607)//8388608)*8)
    put("kernel",os.uname().release)
    put("free",round(os.statvfs(home).f_bavail*os.statvfs(home).f_frsize/1e9,1))
    active=data.get("wallpaper")
    chosen=None
    if isinstance(active,str) and '\0' not in active:
        raw=Path(active)
        if raw.name in BUILTINS:
            chosen=assets/raw.name
        elif raw.is_absolute() and not raw.is_symlink():
            resolved=raw.resolve()
            if resolved.is_relative_to(home) or resolved.is_relative_to('/usr/share/backgrounds'):
                chosen=resolved
    selected=2
    count=0
    for src,title,group in art(home,assets,chosen):
        if src.suffix.lower() not in ('.jpg','.jpeg','.png'):
            continue
        try:
            fd=os.open(src,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
            try:
                mode=os.fstat(fd)
                if not stat.S_ISREG(mode.st_mode) or mode.st_size>32*1024*1024:
                    continue
                header=os.pread(fd,8,0)
                if not (header.startswith(b'\xff\xd8\xff') or header==b'\x89PNG\r\n\x1a\n'):
                    continue
                # Pin the validated inode through launch, even if the path changes.
                os.set_inheritable(fd,True)
                args+=["--ro-bind-fd",str(fd),f"/run/desktop/art/{count}"]
                fd=-1
            finally:
                if fd>=0:
                    os.close(fd)
        except OSError:
            continue
        # Stable across reordering and versioned install directories. No path enters Swift.
        import hashlib
        identity=src.name if src.name in BUILTINS else str(src)
        put("art",title,group,hashlib.sha256(os.fsencode(identity)).hexdigest())
        if chosen==src: selected=count
        count+=1
        if count==120: break
    put("active",selected)
    fd=os.memfd_create('pacific-appearance',flags=0)
    os.write(fd,"\n".join(rows).encode())
    os.lseek(fd,0,os.SEEK_SET)
    return args+["--ro-bind-data",str(fd),"/run/desktop/appearance"]
