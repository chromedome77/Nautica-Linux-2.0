"""Short, read-only probes. Only counters, fixed labels and release numbers survive collection."""
from collections import Counter
import json, os, re, shutil, stat, subprocess, time
from pathlib import Path

WINDOW=1800
LIMIT=1000
FIELDS="PRIORITY,_TRANSPORT,_COMM,_EXE,_SYSTEMD_UNIT,_SYSTEMD_USER_UNIT,MESSAGE_ID,MESSAGE,COREDUMP_CGROUP,COREDUMP_EXE,COREDUMP_COMM,COREDUMP_SIGNAL_NAME"
DUMP="fc2e22bc6ee647b6b90729ab34a250b1"
# A single cgroup kill can emit dozens of journal records and kill multiple children.
RULES={
    "oom":("urgent","Kernel out-of-memory kills","Check memory use and recent jobs before repeating a large workload."),
    "storage":("urgent","Storage error messages","Check the affected drive and confirm that important files have backups."),
    "gpu":("review","Graphics driver faults","Compare the fault times with freezes or graphics jobs."),
    "extension":("review","Nautica extension memory limits reached","Check whether an extension test was running. Recheck after the test ends."),
    "limit":("review","Process group memory limits reached","Check the workload’s own memory budget before blaming system RAM."),
    "chromium":("review","Chromium crash reports","Check whether a browser window closed or a tab stopped responding at that time."),
    "sandbox":("review","SIGSYS inside Nautica extensions","Check whether sandbox tests were running. These records alone cannot distinguish a test from a live extension."),
    "dump":("review","Crash reports","Compare the crash times with the app you were using."),
    "sigsys":("review","SIGSYS crash reports","Check for sandbox tests or a blocked system call around the same time."),
    "script":("info","Shell crashes with desktop or lock screen names","Bash was the executable. Nautica tests use these names. These records alone cannot establish a desktop crash."),
    "audio":("review","Audio warnings","If sound broke up, compare the time with PipeWire or WirePlumber activity."),
    "network":("review","Network warnings","Compare the time with connection drops or a change of network."),
    "bluetooth":("review","Bluetooth warnings","Check whether a Bluetooth device disconnected at the same time."),
    "other":("review","Other error messages","Inspect the journal locally near the last occurrence for context.")
}

def output(*args):
    p=subprocess.run(args,stdin=subprocess.DEVNULL,capture_output=True,timeout=4,check=True,
        env={**{k:os.environ[k] for k in ("XDG_RUNTIME_DIR","DBUS_SESSION_BUS_ADDRESS") if k in os.environ},
             "LC_ALL":"C","PATH":"/usr/bin","SYSTEMD_COLORS":"0"})
    if p.stderr or len(p.stdout)>8*1024*1024:raise ValueError
    return p.stdout

def classify(row):
    msg=row.get("MESSAGE","")
    if not isinstance(msg,str):msg=""
    if row.get("_TRANSPORT")=="kernel":
        if "oom-kill:constraint=CONSTRAINT_MEMCG" in msg:
            return "extension" if re.search(r"/pacific-extension-[0-9]+-[0-9]+\.scope(?:,|/|$)",msg) else "limit"
        if msg.startswith("Memory cgroup out of memory: Killed process"):return "child"
        if msg.startswith("Out of memory: Killed process"):return "oom"
        if re.search(r"\b(?:I/O error, dev|EXT4-fs error|BTRFS error|XFS .*Corruption)",msg,re.I):return "storage"
        if re.search(r"NVRM: Xid|GPU (?:HANG|has fallen off the bus)|amdgpu.*ring .*timeout",msg,re.I):return "gpu"
    if row.get("MESSAGE_ID")==DUMP and (row.get("_EXE")=="/usr/lib/systemd/systemd-coredump"
            or (not row.get("_EXE") and row.get("_COMM")=="systemd-coredum")):
        if (row.get("COREDUMP_EXE") in ("/usr/bin/bash","/bin/bash") and
                row.get("COREDUMP_COMM") in ("PacificNative","gtklock")):return "script"
        if row.get("COREDUMP_EXE")=="/usr/lib/chromium/chromium":return "chromium"
        if row.get("COREDUMP_SIGNAL_NAME")=="SIGSYS" and re.search(r"/pacific-extension-[0-9]+-[0-9]+[.]scope$",row.get("COREDUMP_CGROUP") or ""):return "sandbox"
        return "sigsys" if row.get("COREDUMP_SIGNAL_NAME")=="SIGSYS" else "dump"
    unit=row.get("_SYSTEMD_USER_UNIT") or row.get("_SYSTEMD_UNIT")
    if unit in ("pipewire.service","pipewire-pulse.service","wireplumber.service"):return "audio"
    if unit in ("NetworkManager.service","iwd.service","systemd-networkd.service"):return "network"
    if unit=="bluetooth.service":return "bluetooth"
    if int(row["PRIORITY"])<=3:return "other"
    return ""

def card(key,level,title,detail,step):
    return dict(key=key,level=level,title=title,detail=detail,step=step)

def journal(scope,now):
    name="System journal" if scope=="system" else "User journal"
    base=("/usr/bin/journalctl","--"+scope,"-b","--no-pager","--output=json")
    lines=output(*base,"--output-fields="+FIELDS,"-p","warning",f"--since=@{now-WINDOW}",
                 f"--until=@{now}","-n",str(LIMIT+1)).splitlines()
    if not lines:
        # A silent or inaccessible journal must not produce a clean bill of health.
        latest=json.loads(output(*base,"--output-fields=PRIORITY","-n","1"))
        if not isinstance(latest,dict) or "__REALTIME_TIMESTAMP" not in latest:raise ValueError
    limited=len(lines)>LIMIT
    counts=Counter()
    times={}
    errors=0
    missing=0
    for line in lines[-LIMIT:]:
        row=json.loads(line)
        if row["PRIORITY"] not in ("0","1","2","3","4"):raise ValueError
        at=int(row["__REALTIME_TIMESTAMP"])//1000000
        if not now-WINDOW<=at<=now:raise ValueError
        errors+=row["PRIORITY"]!="4"
        key=classify(row)
        if not isinstance(row.get("MESSAGE"),str) and key in ("","other"):missing+=1
        if key:
            counts[key]+=1
            times[key]=max(at,times.get(key,0))
    # The summary naming the memory group is often logged at info priority.
    if scope=="system" and counts["child"]:
        context=output(*base,"--output-fields=PRIORITY,_TRANSPORT,MESSAGE","_TRANSPORT=kernel","PRIORITY=6",
                       f"--since=@{now-WINDOW}",f"--until=@{now}","-n",str(LIMIT+1)).splitlines()
        for line in context[-LIMIT:]:
            row=json.loads(line)
            if "oom-kill:constraint=CONSTRAINT_MEMCG" not in (row.get("MESSAGE") or ""):continue
            key=classify(row)
            counts[key]+=1
            times[key]=max(int(row["__REALTIME_TIMESTAMP"])//1000000,times.get(key,0))
        if len(context)>LIMIT:limited=True
    n=min(len(lines),LIMIT)
    summary=f"{name} · {n} records at warning level or higher, including {errors} at error level or higher."
    if limited:summary+=f" Only the newest {LIMIT} were checked."
    if missing:summary+=f" Unreadable message fields · {missing}."
    items=[]
    for key,(level,title,step) in RULES.items():
        count=counts[key]
        if not count:continue
        if (key in ("audio","network","bluetooth","other") and count<3):level="info"
        detail=f"{name} · {count} in 30 minutes."
        if key=="extension" or key=="limit":detail+=" A group hit its own limit. This does not establish system-wide memory exhaustion."
        if key=="script":detail+=" These ran under Bash."
        items.append(dict(card(scope+"."+key,level,title,detail,step),count=count,last=times[key]))
    if counts["child"]:
        summary+=f" Process kill messages within memory groups · {counts['child']}."
        if not (counts["limit"] or counts["extension"]):
            items.append(dict(card(scope+".child","review","Memory group kills",
                f"{name} · {counts['child']} process kill messages.","Check which workload reached its memory limit."),last=times["child"]))
    return summary,items,not (limited or missing)

def portal_error():
    lines=output("/usr/bin/journalctl","--user","-b","-u","xdg-desktop-portal-gtk.service",
                 "--no-pager","--output=json","--output-fields=MESSAGE","-n","24")
    for line in reversed(lines.splitlines()):
        row=json.loads(line)
        if "cannot open display" in str(row["MESSAGE"]).lower():
            return int(row["__REALTIME_TIMESTAMP"])//1000000

def units(scope):
    rows=json.loads(output("/usr/bin/systemctl","--"+scope,"list-units","--state=failed",
                     "--no-pager","--plain","--output=json"))
    if not isinstance(rows,list) or any(r["active"]!="failed" for r in rows):raise ValueError
    label="system" if scope=="system" else "user"
    title=f"Failed {label} units"
    detail=f"{title} · {len(rows)}."
    items=[]
    names={r["unit"] for r in rows}
    portal="xdg-desktop-portal-gtk.service"
    if scope=="user" and portal in names:
        items.append(card("userUnits.portal","review","The GTK desktop portal is marked failed",
            "The user service manager lists xdg-desktop-portal-gtk as failed.",
            "At the next normal sign-in, try Open in a GTK app and check the portal again. A failed unit alone does not prove the file dialog is broken."))
        try:at=portal_error()
        except (OSError,ValueError,KeyError,TypeError,OverflowError,RecursionError,subprocess.SubprocessError):at=None
        if at:
            items[-1]["detail"]+=" Its journal recorded a display connection failure at "+time.strftime("%b %d, %H:%M:%S",time.localtime(at))+"."
        names.remove(portal)
    if names:
        items.append(card(scope+"Units.failed","review",title,detail,
            f"Review failed {label} services in systemd before restarting anything."))
    return detail,items,True

def memory():
    info=Path("/proc/meminfo").read_text()
    free,total=[int(re.search("^"+k+r":\s+(\d+) kB$",info,re.M)[1]) for k in ("MemAvailable","MemTotal")]
    if not 0<=free<=total or not total:raise ValueError
    detail=f"RAM available · {free/2**20:.1f} of {total/2**20:.1f} GiB."
    return detail,([card("ram.low","review","Little RAM available",detail,
        "Check which workloads are using memory and recheck after they finish.")] if free<total*.08 else []),True

def disk(path,key,label):
    size,_,available=shutil.disk_usage(path)
    if not size:raise ValueError
    detail=f"{label} space free · {available/2**30:.1f} of {size/2**30:.1f} GiB."
    return detail,([card(key+".low","urgent" if available<2**30 else "review",label+" space is low",
        detail,"Review storage before the next large download or update.")] if available<min(size*.1,10*2**30) else []),True

def package_history(version,path="/var/log/pacman.log"):
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    with os.fdopen(fd,"rb") as stream:
        meta=os.fstat(fd)
        if not stat.S_ISREG(meta.st_mode) or meta.st_uid or meta.st_mode&0o022:return ""
        stream.seek(max(0,meta.st_size-65536))
        for line in reversed(stream.read(65536).decode(errors="replace").splitlines()):
            match=re.fullmatch(r"\[([0-9T:+-]{19,25})\] \[ALPM\] (upgraded|downgraded) pacific-native \(([0-9.:-]{1,40}) -> ([0-9.:-]{1,40})\)",line)
            if match:
                at,verb,old,new=match.groups()
                if new!=version:return ""
                return f" Pacman logged a change from {old} to {new} on {at[:10]} at {at[11:19]}."
    return ""

def native():
    version=output("/usr/bin/pacman","-Q","pacific-native").decode().strip()
    if not re.fullmatch(r"pacific-native [0-9][0-9.:-]{1,40}",version):raise ValueError
    try:history=package_history(version.split()[1])
    except OSError:history=""
    return f"Installed desktop package · {version}."+history,[],True

def scan(home,now):
    summaries=[]
    cards=[]
    gaps=[]
    def probe(key,label,fn,*args):
        try:
            text,items,complete=fn(*args)
            summaries.append(text)
            cards.extend(items)
            if complete:return
            detail="Only part of this reading could be checked."
        except (OSError,ValueError,TypeError,KeyError,IndexError,OverflowError,RecursionError,subprocess.SubprocessError):
            detail="No reliable reading was available."
        gaps.append(key)
        cards.append(card(key+".gap","review",label+" incomplete",detail,
                          "Recheck later. A missing reading cannot confirm recovery."))
    for scope in ("system","user"):
        probe(scope,scope.title()+" journal",journal,scope,now)
        probe(scope+"Units",scope.title()+" services",units,scope)
    probe("ram","Memory",memory)
    probe("root","System storage",disk,"/","root","System")
    probe("home","Home storage",disk,home,"home","Home")
    probe("native","Desktop release",native)
    return dict(readings=summaries,cards=cards,gaps=gaps)

def follow(s,result,now,event):
    active=s.setdefault("tracking",{})
    seen=set()
    alert=""
    for item in result["cards"]:
        key=item["key"]
        seen.add(key)
        old=active.get(key)
        if not old or old["level"]!=item["level"]:
            event(s,now,item["title"]+" · "+item["detail"])
            if item["level"]=="urgent" or (not alert and item["level"]=="review" and not key.endswith(".gap")):
                alert=item["level"]
        item["since"]=old["since"] if old else now
        active[key]={k:item[k] for k in ("level","since","title")}
    for key in list(active.keys()-seen):
        if key.partition(".")[0] in result["gaps"]:continue
        event(s,now,"No longer observed · "+active.pop(key)["title"])
    s["diagnostics"]=result
    return alert
