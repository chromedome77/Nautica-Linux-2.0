"""Read-only host checks. Save counts and named checks, never raw diagnostic output."""
import json,os,re,subprocess,time
from pathlib import Path

WEEK=7*86400
OK,REVIEW,UNKNOWN="OK","Review","Unknown"
BASE="filesystem glibc systemd systemd-libs bash coreutils pam sudo polkit pacman archlinux-keyring openssl ca-certificates dbus bubblewrap libseccomp labwc wayland librsvg python git pacific-native".split()
EXTRA="linux linux-lts linux-zen linux-hardened grub mkinitcpio dracut openssh networkmanager ufw nftables firewalld pacific-shell pacific-swift pacific-admin pacific-care pacific-sentinel pacific-compositor pacific-browser pacifickit-login".split()

def run(*args,seconds=5,warnings=False):
    try:
        p=subprocess.run(["/usr/bin/"+args[0],*args[1:]],env={"PATH":"/usr/bin","LANG":"C","SYSTEMD_COLORS":"0"},
                         stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.PIPE if warnings else subprocess.DEVNULL,timeout=seconds,cwd="/")
        return p.returncode,(p.stdout+b"\n"+(p.stderr or b"")).decode("utf-8","replace").strip()
    except (OSError,subprocess.SubprocessError):return None,""

def checks(store,grants,now):
    rows=[]
    def add(title,status,detail):rows.append((title,status,detail))
    code,out=run("pacman","-Qq")
    packages=set(out.splitlines()) if code==0 else set()
    core=[name for name in BASE+EXTRA if name in packages]
    missing=[name for name in BASE if name not in packages]
    if packages:
        add("Base packages",REVIEW if missing else OK,"Missing from the expected set · "+", ".join(missing) if missing else "Expected runtime and desktop packages are installed.")
    else:add("Base packages",UNKNOWN,"The installed package list was unavailable.")
    code,_=run("pacman","-Dk",seconds=10)
    add("Package database",OK if code==0 else REVIEW if code==1 else UNKNOWN,
        "Local database and dependencies checked." if code==0 else "Check the package database with an administrator.")
    if core:
        code,out=run("ionice","-c","3","/usr/bin/pacman","-Qkk",*core,seconds=45,warnings=True)
        parsed={name:int(n) for name,n in re.findall(r"(?m)^([\w.+-]+): \d+ total files?, (\d+) altered files?$",out)}
        blocked={}
        for name in re.findall(r"(?m)^warning: ([\w.+-]+): .+ \((?:failed to calculate SHA256 checksum|Permission denied)\)$",out):
            blocked[name]=blocked.get(name,0)+1
        changed=[name for name in core if parsed.get(name,0)>blocked.get(name,0)]
        n=sum(blocked.values())
        if n:add("Restricted files",UNKNOWN,f"{n} file checks could not be completed with user permissions. An administrator can verify these separately.")
        count=sum(name in parsed for name in core)
        detail=f"Package metadata checked for {count} of {len(core)} foundational packages. "
        if changed:
            detail+="Inspect differences in "+", ".join(changed)+". Permissions and local changes can explain them."
            if "filesystem: /boot (Permissions mismatch)" in out:detail+=" The boot directory mode differs."
            if "systemd: /var/log/journal (GID mismatch)" in out:detail+=" The journal directory group differs."
        elif n:detail+="No further differences identified in the available results."
        if count!=len(core) or code not in (0,1):detail+=" Some checks were unavailable or timed out."
        if count==len(core) and code==0 and not changed and not n:detail+="No reported differences. This does not verify every file’s contents."
        add("System files",REVIEW if changed else OK if code==0 and count==len(core) and not n else UNKNOWN,detail)
    else:add("System files",UNKNOWN,"No package inventory available.")
    code,out=run("pacman","-Qu",seconds=10)
    n=len(out.splitlines())
    add("Update cache",REVIEW if code==0 and n else UNKNOWN,
        f"{n} updates listed in local package data. Refresh Software Update to confirm." if code==0 and n else
        "No verified live update information. Refresh Software Update for current advisories.")
    unsafe=[];unreadable=0
    for target in ("/","/boot","/etc","/etc/passwd","/etc/shadow","/etc/pam.d","/etc/pacman.conf","/etc/systemd/system","/usr","/usr/bin","/usr/lib","/usr/lib/pacific-native","/usr/bin/pacific-update","/usr/bin/bwrap"):
        try:
            s=os.stat(target)
            if s.st_uid or s.st_mode & (0o027 if target=="/etc/shadow" else 0o022):unsafe.append(target)
        except OSError:unreadable+=1
    add("Ownership and modes",REVIEW if unsafe else UNKNOWN if unreadable else OK,
        ("Check privileged paths · "+", ".join(unsafe)+". " if unsafe else "Checked privileged paths for unexpected ownership or write access. ")+
        (f"{unreadable} unavailable." if unreadable else ""))
    kernel=Path("/usr/lib/modules")/os.uname().release
    add("Running kernel",OK if kernel.is_dir() else REVIEW,
        "Matching module directory present." if kernel.is_dir() else "Kernel modules are missing for this session. Check for a pending restart.")
    def flag(name,file,allowed,good,bad,binary=False):
        try:
            data=Path(file).read_bytes()
            value=str(data[4]) if binary else data.decode().strip()
            if not value.isdecimal():raise ValueError
            passed=int(value) in allowed
            add(name,OK if passed else REVIEW,good if passed else bad)
        except (OSError,IndexError,ValueError):add(name,UNKNOWN,"Unavailable to this session.")
    flag("Secure Boot","/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c",{1},
         "Firmware reports Secure Boot enabled.","Firmware reports Secure Boot off. Review signed boot support before changing settings.",True)
    for name,key,allowed in [("Address randomization","kernel/randomize_va_space",{2}),("Kernel pointers","kernel/kptr_restrict",{1,2}),
                             ("Kernel log access","kernel/dmesg_restrict",{1}),("Process tracing","kernel/yama/ptrace_scope",{1,2,3}),
                             ("Link protection","fs/protected_symlinks",{1}),("Hard link protection","fs/protected_hardlinks",{1})]:
        flag(name,"/proc/sys/"+key,allowed,"Restriction enabled.","Review the "+key.replace("/",".")+" setting and application compatibility.")
    code,out=run("systemctl","--failed","--no-legend","--plain","--no-pager")
    n=len(out.splitlines())
    add("System services",UNKNOWN if code!=0 else REVIEW if n else OK,
        f"{n} failed units. Review the system log." if n and code==0 else "No failed units." if code==0 else "Service status unavailable.")
    for name,units in [("Firewall service",["ufw","firewalld","nftables"]),("Login protection",["pacific-sentinel"]),("System maintenance",["pacific-care-system.timer"])]:
        code,out=run("systemctl","is-active",*units)
        add(name,OK if code==0 and "active" in out.splitlines() else REVIEW if code==3 else UNKNOWN,
            "Active service detected. Rules and effectiveness require separate verification." if code==0 else
            "No active service detected in the expected set. Check for an alternative." if code==3 else "Service state unavailable.")
    if grants is not None:
        modes=[mode for _,mode in grants.allowed.copy().values()]
        add("Application exceptions",REVIEW if modes else OK,f"{modes.count('account')} account and {modes.count('network')} network grants this session. Review in Applications.")
    else:add("Application exceptions",UNKNOWN,"No live session policy available.")
    with store.open() as db:
        totals=dict(db.execute("SELECT kind,count(*) FROM entries WHERE kind IN ('account-locked','critical') AND time BETWEEN ? AND ? GROUP BY kind",(now-WEEK,now)))
    add("Recorded alerts",REVIEW if totals else UNKNOWN,
        f"Last seven days · Lockouts {totals.get('account-locked',0)} · Critical entries {totals.get('critical',0)}. "+
        ("Review Critical activity. A lockout alone does not identify the source." if totals else "Collection may have been paused."))
    return rows

def render(rows,previous):
    states={k:s for k,s,_ in rows}
    chart=[(s,list(states.values()).count(s)) for s in (OK,REVIEW,UNKNOWN)]
    changes=[f"{k} · {previous[k]} → {v}" for k,v in states.items() if k in previous and previous[k]!=v]
    body=["# System security",f"{len(rows)} checks · {chart[1][1]} to review · {chart[2][1]} unknown",
          "Local observations only. A difference can be intentional. Unknowns need more evidence.",
          "# Since the previous saved audit",* (changes or ["No status changes." if previous else "First saved comparison."])]
    for status in (REVIEW,UNKNOWN,OK):
        section=[k+" — "+detail for k,s,detail in rows if s==status]
        if section:body.extend(["# "+("Checks passed" if status==OK else status),*section])
    return "\n".join(body),chart,states

class Auditor:
    def __init__(self,store,grants=None):
        self.store,self.grants=store,grants
        self.next=None

    def enable(self,enabled):
        self.next=time.monotonic()+45 if enabled else None

    def timeout(self):
        return None if self.next is None else max(0,self.next-time.monotonic())

    def scheduled(self):
        self.next=time.monotonic()+3600
        return self.report(weekly=True)

    def report(self,weekly=False,save=True):
        now=int(time.time())
        def due(db):
            row=db.execute("SELECT value FROM meta WHERE key='audit.week'").fetchone()
            return not row or not row[0].isdecimal() or not 0<=now-int(row[0])<WEEK
        if weekly:
            with self.store.open() as db:
                if not due(db):return
        rows=checks(self.store,self.grants,now)
        title="Security audit · "+time.strftime("%Y-%m-%d %H:%M",time.localtime(now))
        with self.store.change() as db:
            if weekly and not due(db):return
            old=db.execute("SELECT value FROM meta WHERE key='audit.states'").fetchone()
            body,chart,states=render(rows,json.loads(old[0]) if old else {})
            if save:
                record=body+"".join(f"\nCHART | {s} | {n}" for s,n in chart)
                db.execute("INSERT OR IGNORE INTO entries(time,kind,title,body,source) VALUES(?,'report',?,?,?)",
                           (now,title,record,"Weekly audit" if weekly else "On demand"))
                db.execute("INSERT OR REPLACE INTO meta VALUES('audit.states',?)",(json.dumps(states),))
                if weekly:db.execute("INSERT OR REPLACE INTO meta VALUES('audit.week',?)",(str(now),))
        return title,body,chart
