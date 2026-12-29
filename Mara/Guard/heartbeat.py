#!/usr/bin/python3 -IB
"""Local user timer and one fixed, data-only mailbox for the isolated Swift view."""
import fcntl, hashlib, json, os, re, secrets, stat, sys, time
from pathlib import Path

sys.path.insert(0,str(Path(__file__).resolve().parent))
import diagnostics, reporting, signins, memory, sources, watch, vigilance, compute, advisor, requests_ui, answers, connect, correspondence, sender

def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()

shared_key="shared-"+digest("local.app.Mara")[:16]
APP_HOME=".local/state/pacific-native/app-homes/"+digest(shared_key)
MAILBOX=APP_HOME+"/.mara"
PRIVATE=".local/state/mara-watch"
MAX=1024*1024

def folder(home,relative):
    fd=os.open(home,os.O_DIRECTORY|os.O_NOFOLLOW)
    try:
        for part in relative.split('/'):
            try:os.mkdir(part,0o700,dir_fd=fd)
            except FileExistsError:pass
            child=os.open(part,os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=fd)
            os.close(fd)
            fd=child
            meta=os.fstat(fd)
            if meta.st_uid!=os.getuid() or meta.st_mode&0o022:raise PermissionError
        if os.fstat(fd).st_mode&0o077:raise PermissionError
        return fd
    except BaseException:
        os.close(fd)
        raise

def load(fd,name,default,limit=MAX):
    try:file=os.open(name,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=fd)
    except FileNotFoundError:return default
    with os.fdopen(file,"rb") as stream:
        meta=os.fstat(file)
        if meta.st_uid!=os.getuid() or meta.st_nlink!=1 or not stat.S_ISREG(meta.st_mode) or meta.st_size>limit:raise ValueError
        data=json.loads(stream.read(limit+1))
        if not isinstance(data,dict):raise ValueError
        return data

def save(fd,name,data):
    blob=json.dumps(data,separators=(',',':'),ensure_ascii=False,allow_nan=False).encode()
    if len(blob)>MAX:raise ValueError
    tmp=".new-"+secrets.token_hex(12)
    file=os.open(tmp,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=fd)
    try:
        with os.fdopen(file,"wb") as stream:
            stream.write(blob)
            stream.flush()
            os.fsync(file)
        os.replace(tmp,name,src_dir_fd=fd,dst_dir_fd=fd)
        os.fsync(fd)
    except BaseException:
        os.unlink(tmp,dir_fd=fd)
        raise

def initial():
    return dict(version=1,paused=False,online=True,local=True,heartbeat=0,count=0,chapter=0,checks=[],
        journal=[],notes=[],events=[],weights={},baseline={},accepted=0,reference="",receipt="",message="",
        news=dict(sources.EMPTY),alerts=True,alerted=0,streak=0,advice="",focus="",consistent=False,inference=0,warned=0,compute=dict(model="",reason="Waiting for a GPU reading.",low=False,free=0,total=0),lastModel="",reports=dict(known=False,latest=0,cards=[]),
        queried=0,email=True,lastMail={},mailStatus="Only urgent warnings go to your emailme account.")

def publish(fd,s,now,job=""):
    view={k:v for k,v in s.items() if k not in ("weights","baseline","chapter","focus","alerted","inference","warned","lastMail","queried","thread","rootThread","secondary","evaluatedSecurity","reported","tracking","diagnosticAlert")}
    view["job"]=job
    view["cards"]=advisor.cards(s)
    view["answers"]=answers.items(s)
    view["recordsKnown"]=s["reports"]["known"]
    view["themes"]=memory.themes(s,now)
    save(fd,"view.json",view)

def event(s,now,text):
    s["events"].insert(0,dict(at=now,text=text))
    del s['events'][48:]

def check(home,s,now,adopt=""):
    old=s["checks"]
    try:
        result=watch.scan(home,s["baseline"])
        fingerprint=digest(json.dumps(result["observed"],sort_keys=True))
        if adopt:
            if fingerprint==adopt==s["reference"]:
                result=watch.scan(home,result["observed"])
                s["message"]="Reference updated. Policy checks still apply."
                s["accepted"]=now
            else:s["message"]="The evidence changed. Review again."
        s["reference"]=fingerprint if result["baseline"]!=result["observed"] else ""
        s["baseline"]=result["baseline"]
        s["checks"]=result["checks"]
        if not s["accepted"]:s["accepted"]=now
    except Exception:
        s["reference"]=""
        s["checks"]=[dict(title="Local watch",detail="Unable to read local checks.",status="unknown",priority="unknown")]
    if old!=s["checks"]:
        for row in s["checks"]:
            if row not in old and (old or row['status']!='ok'):
                event(s,now,row["title"]+" · "+row["detail"])
        if not old:event(s,now,"The first reading sets a reference. A match can still miss threats.")
    s["heartbeat"]=now
    s["count"]+=1
    def repeat():
        second=watch.scan(home,s["baseline"])
        return second["checks"]==s["checks"] and digest(json.dumps(second["observed"],sort_keys=True))==fingerprint
    ask=vigilance.update(s,old,now,repeat)
    if not s["consistent"]:s["reference"]=""
    return ask

def command(s,request,now):
    receipt=request.get("id")
    if not isinstance(receipt,str) or not re.fullmatch('[A-Za-z0-9-]{1,64}',receipt):return ""
    if receipt==s["receipt"]:return ""
    s["receipt"]=receipt
    action=request.get("action")
    value=request.get("value","")
    if not isinstance(value,str) or not isinstance(action,str):action=""
    s["message"]=""
    if action=="pause":
        s["paused"]=True
        s["message"]="Watch, research and reports paused."
    elif action=="resume":
        s["paused"]=False
        s["message"]="Watch resumed."
    elif action=="remember" and 0<len(value.strip())<=240 and value.isprintable():
        s["notes"].insert(0,dict(text=" ".join(value.split()),at=now))
        s["message"]="Saved locally."
    elif action=="forget":
        s.update(notes=[],weights={},journal=[],stories=[],chapter=0)
        s["message"]="Notes, themes and reports cleared. The watch reference stays."
    elif action in ("online","local","alerts","email") and value in ("on","off"):
        s[action]=value=="on"
        if action=="email":s["mailStatus"]="Urgent alerts enabled." if s["email"] else "Email alerts off."
        if action=="local" and not s["local"] and s["focus"]:
            s["focus"]=""
            s["advice"]=vigilance.describe(s)
        s["message"]="Preference saved."
    elif action in ("connect","newthread","stopthread") and not s["paused"]:
        if action=="stopthread":
            s.update(replies=False,threadStatus="Email replies are off.",message="Email replies are off.")
        elif action=="newthread" and not s["connected"]:s["message"]="Connect a separate Gmail account first."
    elif action=="answer":s["message"]=answers.deliver(s,value,now)
    elif action in ("inbox","review","research","demo"):pass
    elif action=="adopt" and value and not s["paused"]:return value
    elif action=="report" and not s["paused"]:s["message"]="Collecting local evidence."
    elif action=="check" and not s["paused"]:s["message"]="Local checks refreshed."
    else:s["message"]="Request refused. Refresh the view and try again."
    return ""

def run(home,now):
    private=folder(home,PRIVATE)
    try:
        fcntl.flock(private,fcntl.LOCK_EX)
        ui=folder(home,MAILBOX)
        try:
            s=load(private,"state.json",initial())
            if s.get("version")!=1:raise ValueError
            s.setdefault("threadStatus","Connect a second account for private Q&A.")
            s.setdefault("replies",False)
            s["connected"]=sender.configured()
            s["senderAddress"]=load(private,"sender.json",{}).get("address","")
            try:request=load(ui,"request.json",None,4096)
            except (OSError,ValueError,RecursionError):request={}
            if request is not None:
                try:os.unlink("request.json",dir_fd=ui)
                except FileNotFoundError:request={}
            action=request.get("action","") if request else ""
            if request and (request.get("id")==s["receipt"] or not isinstance(request.get("id"),str) or
                    not re.fullmatch('[A-Za-z0-9-]{1,64}',request["id"])):
                request={}
                action=""
            accept=command(s,request,now) if request else ""
            requests_ui.service(ui,s,request,now,save)
            memory.age(s,now)
            due=not s["paused"] and (request is None or action in ("check","report","resume","adopt","online"))
            prioritize=due and check(home,s,now,accept)
            mail=""
            write=False
            if due:
                if action=="report":
                    s.setdefault("evaluatedSecurity",s["reports"]["latest"])
                    s["reports"]=advisor.signals.recent(home,now)
                else:mail=advisor.observe(home,s,now)
                level=diagnostics.follow(s,diagnostics.scan(home,now),now,event)
                if level and s["alerts"] and action!="report" and (level=="urgent" or now-s.get("diagnosticAlert",0)>=3600):
                    try:
                        vigilance.alert(level=="urgent",diagnostic=True)
                        s["diagnosticAlert"]=now
                    except (OSError,vigilance.subprocess.SubprocessError):pass
                write=action=="report" or reporting.due(s,now)
            if due or action=="local":compute.meter(s)
            def commit(job=""):
                save(private,"state.json",s)
                publish(ui,s,now,job)
            if action=="connect" and not s["paused"] and s["senderAddress"]:
                connect.start(ui,s,now,lambda:save(private,"state.json",s),commit)
            elif action=="newthread" and s["connected"] and not s["paused"]:
                if now-s.get("lastThread",0)>=90:
                    s["lastThread"]=now
                    correspondence.poll(s,now,lambda:save(private,"state.json",s),True)
                    s["message"]=s["threadStatus"]
                else:s["message"]="Wait 90 seconds before restarting Q&A."
            commit("Preparing report" if write else "")
            if mail:
                s["lastMail"][mail]=now
                commit("Sending urgent alert")
                advisor.deliver(s,mail,now)
                commit()
            if due and action!="report" and s["online"] and now-s["news"]["attempted"]>=memory.DAY:
                commit("Checking Arch news")
                try:s["news"]=sources.refresh(s["news"],now)
                except Exception:s["news"].update(attempted=now,error=True)
                commit()
            if request is None and due and s["replies"] and s["connected"]:
                commit("Checking Q&A")
                correspondence.poll(s,now,lambda:save(private,"state.json",s))
                commit()
            if write:
                commit("Preparing report")
                reporting.compose(s,now)
                if action=="report":
                    s["journal"][0]["sections"].insert(1,dict(title="Sign-in evidence · 7 days",text=signins.review(now)))
                    s["message"]="System report ready."
                commit()
            elif prioritize:
                commit("Reviewing changes")
                vigilance.advise(s,now)
                commit()
            if due and s["compute"]["low"]:
                compute.warn(s,now)
                commit()
            return s
        finally:os.close(ui)
    finally:os.close(private)

def cli(args):
    home=Path.home()
    os.umask(0o077)
    if args==["--prepare"]:
        for part in (MAILBOX,PRIVATE):os.close(folder(home,part))
    elif args in (["--status"],["--recall"]):
        fd=folder(home,MAILBOX)
        try:
            s=load(fd,"view.json",{})
            if args==["--status"]:
                print({k:s.get(k) for k in ("paused","heartbeat","count","job","checks")})
            else:
                state=folder(home,PRIVATE)
                try:
                    record=load(state,"state.json",initial())
                    now=int(time.time())
                    memory.age(record,now)
                    print(json.dumps(dict(themes=memory.themes(record,now),news=record["news"]),ensure_ascii=False))
                finally:os.close(state)
        finally:os.close(fd)
    elif not args:run(home,int(time.time()))
    else:raise SystemExit("Use --prepare, --status, --recall, or no arguments for a single check.")
if __name__=="__main__":cli(sys.argv[1:])
