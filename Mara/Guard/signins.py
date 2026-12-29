"""On-demand local evidence from the journal. Never echo unrecognized account fields or message text."""
from bisect import bisect_right
from collections import Counter, defaultdict
from datetime import datetime
from ipaddress import ip_address, IPv6Address
import json, os, re, subprocess
from pathlib import Path
from diagnostics import output

WINDOW, LIMIT, GROUPS = 7*86400, 6000, 32
SSH = {"/usr/bin/sshd","/usr/lib/ssh/sshd-session","/usr/lib/ssh/sshd-auth"}
PAM = {"/usr/bin/login":"login","/usr/bin/greetd":"greetd","/usr/bin/gtklock":"gtklock",
       "/usr/bin/xrdp":"xrdp","/usr/bin/xrdp-sesman":"xrdp-sesman"}
AUTH = re.compile(r"(Accepted|Failed) (password|publickey|keyboard-interactive(?:/pam)?|none|hostbased|gssapi-with-mic) for (invalid user )?(.{1,256}?) from ([a-fA-F0-9:.]{2,45}) port [0-9]{1,5}\b")
MASK = "unknown account"
FAIL, OK, PROBE = "failed","accepted","invalid user"
LOCAL = {"Console","Greeter","Screen unlock"}
def address(value):
    if not re.fullmatch(r"[0-9a-fA-F.:]{2,45}",value):return ""
    try:ip=ip_address(value)
    except ValueError:return ""
    if isinstance(ip,IPv6Address) and ip.ipv4_mapped:ip=ip.ipv4_mapped
    if ip.is_multicast or ip.is_unspecified:return ""
    return str(ip)

def accounts():
    # Only local names. Avoid a network directory lookup for anything entered at a login prompt.
    names={}
    for line in Path("/etc/passwd").read_text().splitlines():
        fields=line.split(":")
        if len(fields)==7 and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_.-]{0,31}\$?",fields[0]):
            names[fields[0]]=int(fields[2])
    return names

def parse(row,names):
    msg,exe,uid=(row.get(k) for k in ("MESSAGE","_EXE","_UID"))
    if not all(isinstance(k,str) for k in (msg,exe,uid)) or len(msg)>4096:return
    if uid!="0" and not (exe=="/usr/bin/gtklock" and uid==str(os.getuid())):return
    def target(name):
        return name if name in names else MASK
    if exe in SSH:
        if m:=AUTH.match(msg):
            ip=address(m[5])
            if ip:return "SSH",ip,MASK if m[3] else target(m[4]),m[2],m[1].lower()
        if m:=re.match(r"Invalid user .{1,256}? from (\S+) port \d+\b",msg):
            ip=address(m[1])
            if ip:return "SSH",ip,MASK,"account check",PROBE
        service="sshd"
    elif not (service:=PAM.get(exe)):return
    if service=="login" and (m:=re.fullmatch(r"FAILED LOGIN \d+ FROM (\S+) FOR (.{1,256}?), .+",msg)):
        place=m[1].removeprefix("/dev/")
        if re.fullmatch("tty[0-9]{1,3}",place):return "Console",place,target(m[2]),"login",FAIL
        return "Login",address(place) or "source unavailable",target(m[2]),"login",FAIL
    if service in ("greetd","login") and (m:=re.match(rf"pam_unix\({service}:session\): session opened for user ([^ (]+)",msg)):
        # Greeter service sessions also appear on every return to the login screen.
        if names.get(m[1],-1)==0 or 1000<=names.get(m[1],-1)<65534:
            return ("Greeter" if service=="greetd" else "Console"),"local",m[1],"session opened",OK
    if not msg.startswith(f"pam_unix({service}:auth): authentication failure;"):return
    fields=dict(re.findall(r"(?:^| )(tty|rhost|user)=([^ ]*)",msg))
    ip=address(fields.get("rhost",""))
    tty=fields.get("tty","").removeprefix("/dev/")
    if service in ("sshd","xrdp-sesman","xrdp"):
        kind="SSH" if service=="sshd" else "Remote desktop"
        place=ip or "source unavailable"
    elif service=="login":
        kind,place=("Console",tty) if not fields.get("rhost") and re.fullmatch(r"tty\d{1,3}",tty) else ("Login",ip or "source unavailable")
    else:
        kind,place=("Greeter" if service=="greetd" else "Screen unlock"),"local"
    return kind,place,target(fields.get("user")),"PAM",FAIL

def summarize(rows,names,now,partial=False):
    events=[]
    for row in rows:
        if not isinstance(row,dict):partial=True;continue
        try:at=int(row["__REALTIME_TIMESTAMP"])/1000000
        except (KeyError,ValueError,TypeError):partial=True;continue
        if not now-WINDOW<=at<now+1:continue
        if not isinstance(row.get("MESSAGE"),str):partial=True;continue
        if event:=parse(row,names):
            events.append((at,str(row.get("_BOOT_ID","")),str(row.get("_PID","")),event))
    # Prefer a final verdict to its PAM line or invalid-name preamble from the same process.
    groups=defaultdict(list)
    verdicts={}
    for at,boot,pid,event in sorted(events,key=lambda item:(item[0],item[-1][-1]==FAIL and item[-1][-2]!="PAM"),reverse=True):
        kind,place,who,method,outcome=event
        process=(boot,pid,kind,place)
        if pid and boot and (method=="PAM" or outcome==PROBE) and 0<=verdicts.get(process,-1)-at<=15:continue
        if method!="PAM" and outcome==FAIL:verdicts[process]=at
        groups[event].append(at)
    def stamp(at):
        return datetime.fromtimestamp(at).strftime("%b %d %H:%M:%S")
    totals=Counter()
    sources=set()
    failed=defaultdict(list)
    for (kind,place,who,method,outcome),times in groups.items():
        local=kind in LOCAL
        totals[local,outcome]+=len(times)
        if not local and address(place):sources.add(place)
        if outcome==FAIL and who!=MASK and (local or address(place)):
            failed[kind,place,who].extend(times)
    follow={}
    for event,times in groups.items():
        kind,place,who,method,outcome=event
        if outcome!=OK:continue
        prior=sorted(failed.get((kind,place,who),[]))
        for when in times:
            i=bisect_right(prior,when)
            if i and 0<when-prior[i-1]<=1800:
                follow[event]=f"Review success at {stamp(when)} after failure at {stamp(prior[i-1])}."
                break
    lines=[f"{stamp(now-WINDOW)} – {stamp(now)} · local time · available journal records",
           f"Remote or unspecified source · {totals[False,FAIL]} failed · {totals[False,OK]} accepted · {totals[False,PROBE]} invalid-name notices · {len(sources)} distinct IPs",
           f"Local · {totals[True,FAIL]} failures · {totals[True,OK]} user sessions opened"]
    def priority(item):
        (kind,place,who,method,outcome),times=item
        return ((kind,place,who,method,outcome) not in follow,kind in LOCAL,outcome!=OK if kind not in LOCAL else outcome==OK,-len(times),-max(times))
    for (kind,place,who,method,outcome),times in sorted(groups.items(),key=priority)[:GROUPS]:
        span=stamp(min(times))+(f" – {stamp(max(times))}" if len(times)>1 else "")
        lines.append(f"{kind} · {place} · {who} · {method} · {outcome} × {len(times)}\n{span}")
        if flag:=follow.get((kind,place,who,method,outcome)):lines.append(flag)
    if len(groups)>GROUPS:lines.append(f"{len(groups)-GROUPS} more groups included in totals only.")
    if partial:lines.append("Coverage incomplete. Some history was missing, unreadable or outside the record limit.")
    lines.append("SSH decisions, remote desktop PAM failures, console, greeter and lock records only. Missing entries can hide activity. One connection can produce several records. An IP can be shared. Unknown names are hidden. No passwords collected.")
    return "\n".join(lines)

def review(now):
    base=("/usr/bin/journalctl","--no-pager","--output=json")
    try:
        start=now-WINDOW
        before=output(*base,"--system","--output-fields=PRIORITY",f"--until=@{start}","-n1")
        logs=output(*base,"--output-fields=_EXE,_UID,_PID,MESSAGE",f"--since=@{start}",f"--until=@{now}",
                    f"-n{LIMIT+1}",*("_EXE="+exe for exe in sorted(SSH|PAM.keys()))).splitlines()
        if not logs and not before:
            if not output(*base,"--system","--output-fields=PRIORITY","-n1"):raise ValueError
        return summarize([json.loads(line) for line in logs[-LIMIT:]],accounts(),now,not before or len(logs)>LIMIT)
    except (OSError,ValueError,TypeError,OverflowError,RecursionError,subprocess.SubprocessError):
        return "Sign-in history unavailable. I could not verify recent remote or local activity."
