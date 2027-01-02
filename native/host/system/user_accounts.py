#!/usr/bin/python3 -I
"""Local account operations. Run mutations only through Pacific Admin or a user's own PAM conversation."""
from dataclasses import dataclass
from datetime import date, datetime, timezone
import fcntl
import grp
import os
from pathlib import Path
import pwd
import re
import secrets
import stat
import subprocess
import sys

HELPER=Path("/usr/lib/pacific-native/user_accounts.py")
BROKER=Path("/usr/bin/pacific-admin")
ENV={"PATH":"/usr/bin","LANG":"C.UTF-8","LC_ALL":"C.UTF-8"}
MESSAGES={0:"Changes applied.",10:"Accounts changed. Review the list and try again.",
          11:"Keep at least one active local administrator.",12:"That account, group or home folder already exists.",
          13:"Account created. Set its password to finish setup.",14:"That login shell is unavailable.",
          15:"This change is unavailable for your account.",16:"Another account change is in progress.",
          17:"Sign out of that account before removing it.",126:"Approval cancelled. No changes made."}


@dataclass(frozen=True)
class Person:
    uid:int
    name:str
    full:str
    shell:str
    admin:bool
    primary:bool=False


def people():
    # Only local records. A directory-service identity may have the very same numeric range.
    wheel=grp.getgrnam("wheel")
    result={}
    for raw in Path("/etc/passwd").read_text(errors="replace").splitlines():
        name,_,uid,gid,gecos,home,shell=raw.split(":")
        if not uid.isdecimal() or not 1000<=int(uid)<60000 or not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_.-]{0,63}",name):
            continue
        if Path(shell).name in ("false","nologin","sync","halt","shutdown","git-shell") or not home.startswith("/home/"):
            continue
        record=pwd.getpwnam(name)
        if record.pw_uid!=int(uid) or record.pw_dir!=home or int(uid) in result:
            raise ValueError
        primary=int(gid)==wheel.gr_gid
        result[int(uid)]=Person(int(uid),name,gecos.split(",")[0],shell,primary or name in wheel.gr_mem,primary)
    return result


def trusted(path):
    try:
        s=path.stat()
        return stat.S_ISREG(s.st_mode) and s.st_uid==0 and not s.st_mode&0o022 and bool(s.st_mode&0o001)
    except OSError:
        return False


def shells():
    choices={}
    for line in Path("/etc/shells").read_text().splitlines():
        shell=line.partition("#")[0].strip()
        if not re.fullmatch(r"/(?:usr/)?bin/[a-zA-Z0-9_.+-]+",shell):
            continue
        path=Path(shell)
        if path.name in ("git-shell","rbash","nologin","false","sync","halt","shutdown","systemd-home-fallback-shell"):
            continue
        if trusted(path) and path.resolve().parent==Path("/usr/bin"):
            choices.setdefault(path.name,shell)
    return list(choices.values())


def usable(person):
    if not person.admin or not person.shell or not trusted(Path(person.shell)):
        return False
    if not any(Path(s).resolve()==Path(person.shell).resolve() for s in shells()):
        return False
    def query(*cmd):
        return subprocess.check_output(cmd,env=ENV,text=True,timeout=5,stdin=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    state=query("/usr/bin/passwd","-S",person.name).split()
    if len(state)<2 or state[0]!=person.name or state[1] not in ("P","PS"):
        return False
    dates={k.strip():v.strip() for k,_,v in (line.partition(":") for line in query("/usr/bin/chage","-i","-l",person.name).splitlines())}
    today=datetime.now(timezone.utc).date()
    return all(dates[k]=="never" or date.fromisoformat(dates[k])>today for k in ("Account expires","Password expires","Password inactive"))


def available(name):
    if not re.fullmatch(r"[a-z][a-z0-9_-]{0,31}",name) or os.path.lexists("/home/"+name):
        return False
    for lookup in (pwd.getpwnam,grp.getgrnam):
        try:lookup(name)
        except KeyError:continue
        return False
    return True


def allowed(actor,target,action,value):
    if action=="add":
        return actor.admin and target is None and bool(re.fullmatch(r"[a-z][a-z0-9_-]{0,31}",value))
    if target is None or not actor.admin and actor!=target:
        return False
    if action=="password":return not value
    if action=="shell":return value in shells()
    if not actor.admin:return False
    if action=="full":return 0<len(value.encode())<=128 and value.isprintable() and not value.startswith("-") and not set(value)&set(":,")
    if action=="role":return not target.primary and value==("standard" if target.admin else "admin")
    return action=="remove" and actor!=target and not value


def run(*args):
    return subprocess.run(["/usr/bin/"+args[0],*args[1:]],cwd="/",env=ENV).returncode


def change(uid,action,target_id,name,value):
    # Under the system-wide lock, re-resolve identities and roles after interactive authorization.
    accounts=people()
    actor=accounts.get(uid)
    target=accounts.get(target_id)
    if not actor or not actor.admin:return 15
    if (target.name if target else "")!=name or not allowed(actor,target,action,value):return 10
    if action=="add":
        if not available(value):return 12
        if "/bin/bash" not in shells() and "/usr/bin/bash" not in shells():return 14
        if run("useradd","-m","-U","-s","/bin/bash",value):return 1
        # useradd starts locked. Never send a password through IPC, a file or argv.
        return 13 if run("passwd",value) else 0
    if target.admin and action in ("remove","role"):
        if not any(usable(p) for p in accounts.values() if p.admin and p.uid!=target.uid):return 11
    if action=="role":
        return run("gpasswd","-a" if value=="admin" else "-d",name,"wheel")
    if action=="remove":
        # userdel refuses a running login. Keep its home and never force removal.
        return 17 if run("userdel",name) else 0
    if action=="shell":return run("usermod","-s",value,name)
    if action=="full":
        suffix=pwd.getpwnam(name).pw_gecos.partition(",")
        return run("usermod","-c",value+suffix[1]+suffix[2],name)
    if action=="password":return run("passwd",name)
    return 15


def elevated(args):
    if os.geteuid()!=0 or Path(__file__)!=HELPER or not trusted(HELPER) or len(args)!=4:return 15
    actor=int(os.environ["SUDO_UID"])
    with open("/run/pacific-native-users.lock","a") as lock:
        try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:return 16
        return change(actor,args[0],int(args[1]),args[2],args[3])


def request(actor,target,action,value,stopped):
    if os.getenv("PACIFIC_TEST")=="1" or stopped():return "Test desktop. No account was changed."
    if not allowed(actor,target,action,value):return MESSAGES[15]
    if action=="add" and not available(value):return MESSAGES[12]
    name=target.name if target else ""
    if action=="password" and actor==target:
        args=["/usr/bin/passwd"]
    elif action=="shell" and actor==target and not actor.admin:
        args=["/usr/bin/chsh","-s",value]
    else:
        if not trusted(BROKER) or not trusted(HELPER):return "Pacific Admin and the installed desktop are required."
        why={"add":"Create a standard account for "+value,"password":"Set a new password for "+name,
             "role":"Make "+name+" "+value,"remove":"Remove "+name+" and keep the home folder",
             "full":"Change the display name of "+name,"shell":"Change the login shell of "+name}
        args=[str(BROKER),"--why",why[action],str(HELPER),action,str(target.uid if target else 0),name,value]
    if action in ("password","add") or args[0]=="/usr/bin/chsh":
        args=["/usr/bin/foot","--config=/dev/null","--title=Nautica · "+(name or value),*args]
    env={**ENV,**{k:os.environ[k] for k in ("HOME","XDG_RUNTIME_DIR","WAYLAND_DISPLAY") if k in os.environ}}
    result=subprocess.run(args,cwd="/",env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=240)
    return MESSAGES.get(result.returncode,"Couldn’t confirm the change. Check the account and retry.")


class Controller:
    def __init__(self):
        self.token=""
        self.snapshot={}

    def handle(self,fields,stopped):
        message=""
        try:
            current=people()
            me=os.getuid()
            if fields!=["refresh","users"]:
                token,_,action,uid,value=fields
                uid=int(uid)
                if not token or token!=self.token or self.snapshot!=current or me not in current or (uid==0)!=(action=="add"):
                    message=MESSAGES[10]
                else:
                    self.token=""
                    message=request(current[me],current.get(uid),action,value.strip(),stopped)
                    current=people()
            self.snapshot=current
            self.token=secrets.token_hex(12)
            rows=[("account",p.uid,p.name,p.full or p.name,p.shell or "—",int(p.admin),int(p.uid==me),int(p.primary))
                  for p in sorted(current.values(),key=lambda p:(p.uid!=me,p.name.casefold()))]
            rows.extend(("shell",s) for s in shells())
            if me not in current:message="This sign-in isn’t a local desktop account."
        except (OSError,ValueError,KeyError,subprocess.SubprocessError):
            self.token=secrets.token_hex(12)
            self.snapshot={}
            message="Couldn’t confirm account information. Refresh to check."
            rows=[]
        return [("status",self.token,"users",message),*rows]


if __name__=="__main__":
    try:sys.exit(elevated(sys.argv[1:]))
    except (OSError,KeyError,ValueError,subprocess.SubprocessError):sys.exit(1)
