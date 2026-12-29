"""Advice is grounded in the most recent readout. No untrusted text reaches an email."""
from http.client import HTTPSConnection,HTTPException
from urllib.parse import quote
import json, re, ssl, subprocess
import preflight, signals, brain

HEADLINES={
    "sources":"Hold off on new downloads until the source is verified.",
    "updates":"Check who can approve updates.",
    "services":"Something changed in startup services.",
    "login":"I’d check what starts at sign-in.",
    "packages":"Does this match what you installed?"
}

def cards(s):
    items=list(s["reports"]["cards"])+s.get("diagnostics",{}).get("cards",[])
    for row in s["checks"]:
        if row["status"]=="ok":continue
        group=brain.GROUPS.get(row["title"])
        missing=not group or row["status"]=="unknown"
        items.append(dict(level="review" if missing else row["priority"],
            title="I can’t verify "+row["title"].lower()+" yet." if missing else HEADLINES[group],
            detail=row["detail"],step=brain.STEPS["retry" if missing else group]))
    return sorted(items,key=lambda r:{"urgent":0,"review":1,"info":2}.get(r["level"],3))

def observe(home,s,now):
    previous=s.get("evaluatedSecurity",s["reports"]["latest"])
    s["reports"]=signals.recent(home,now)
    s["evaluatedSecurity"]=s["reports"]["latest"]
    remote=any(r["level"]=="urgent" for r in s["reports"]["cards"])
    policy=s["consistent"] and any(r["priority"]=="urgent" for r in s["checks"])
    if not s["email"]:return ""
    for kind,active in (("signin",remote),("policy",policy)):
        if active and now-s["lastMail"].get(kind,0)>=21600:
            if kind=="signin" and previous==s["reports"]["latest"]:continue
            return kind
    return ""

def deliver(s,kind,now):
    import notify_owner
    if notify_owner.send(kind):
        s["mailStatus"]="Gmail accepted the urgent alert."
    else:s["mailStatus"]="Email unconfirmed. Check your keyring and Sent folder."

def _listing(value):
    if not preflight.PACKAGE.fullmatch(value):raise ValueError
    result=subprocess.run(["/usr/bin/pacman","-Si","--",value],stdin=subprocess.DEVNULL,
        capture_output=True,timeout=4,check=True,env={"LC_ALL":"C","PATH":"/usr/bin"})
    if result.stderr or len(result.stdout)>262144:raise ValueError
    fields={}
    for label in ("Name","Repository","Architecture","Version"):
        fields[label],=re.findall("^"+label+r"[ \t]*:[ \t]*(\S+)[ \t]*$",result.stdout.decode(),re.M)
    if fields["Name"]!=value or fields["Repository"] not in ("core","extra","multilib") or fields["Architecture"] not in ("any","x86_64"):raise ValueError
    return fields

def research(value):
    try:fields=_listing(value)
    except (OSError,ValueError,subprocess.SubprocessError):
        return dict(title="I kept this lookup local.",level="review",detail="Only a name in the local Arch core, extra or multilib index can be researched here.",step="Check a link locally with Review. I never visit a pasted link.")
    repo,arch=fields["Repository"],fields["Architecture"]
    path=f"/packages/{repo}/{arch}/{quote(value,safe='')}/"
    try:
        ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.load_verify_locations("/etc/ssl/cert.pem")
        conn=HTTPSConnection("archlinux.org",timeout=6,context=ctx)
        try:
            conn.request("GET",path+"json/",headers={"Accept":"application/json","Connection":"close"})
            with conn.getresponse() as response:
                if response.status!=200 or response.headers.get_content_type()!="application/json":raise ValueError
                data=response.read(131073)
                if len(data)>131072:raise ValueError
                entry=json.loads(data)
        finally:conn.close()
        if (entry["pkgname"],entry["arch"],entry["repo"])!=(value,arch,repo):raise ValueError
        current=(str(entry["epoch"])+":" if entry.get("epoch") else "")+entry["pkgver"]+"-"+entry["pkgrel"]
        same=fields["Version"]==current
        return dict(title="The Arch listing agrees with your index." if same else "Your index and Arch list different versions.",
            level="info" if same else "review", detail="I compared the package name, repository, architecture and version with Arch Linux. That check does not verify a downloaded file.",
            step="https://archlinux.org"+path)
    except (OSError,HTTPException,ValueError,TypeError,KeyError,RecursionError):
        return dict(title="I couldn’t verify this with Arch.",detail="The official lookup failed or the record didn’t match.",level="review",step="Try again later. Leave the file unopened until you confirm the source.")
