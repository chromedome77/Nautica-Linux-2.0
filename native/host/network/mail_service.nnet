"""One reviewed message at a time. Passwords travel only through private pipes."""
from email.message import EmailMessage
from email.utils import formatdate,make_msgid
import mimetypes,os,re,secrets,smtplib,ssl,stat,subprocess,time
from pathlib import Path
from host.files.variants_service import Problem

LIMIT=16<<20
BODY=1<<20


def address(value):
    local,sep,domain=value.partition("@")
    if (not sep or len(value)>150 or not re.fullmatch(r"[A-Za-z0-9_%+.-]{1,64}",local) or ".." in local or
        local.startswith(".") or local.endswith(".") or "." not in domain or
        not all(re.fullmatch("[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?",label) for label in domain.split("."))):
        raise ValueError
    return value


def keyring(action,value=""):
    env={"LANG":"C.UTF-8","PATH":"/usr/bin","HOME":str(Path.home()),"XDG_RUNTIME_DIR":"/run/user/"+str(os.getuid())}
    env["DBUS_SESSION_BUS_ADDRESS"]="unix:path="+env["XDG_RUNTIME_DIR"]+"/bus"
    args=["/usr/bin/secret-tool",action]
    if action=="store":args+=["--label=Nautica OS · Gmail"]
    p=subprocess.run(args+["application","org.pacific.native.mail","service","gmail"],env=env,input=value.encode(),capture_output=True,timeout=25)
    if p.returncode:raise OSError
    if action=="lookup":
        sender,secret=p.stdout.decode().strip().split("\t")
        return address(sender),secret


def gmail(sender,secret,message=None):
    server=smtplib.SMTP_SSL("smtp.gmail.com",465,timeout=15,context=ssl.create_default_context())
    try:
        server.login(sender,secret)
        if message is not None:
            if server.send_message(message):raise ValueError
    finally:server.close()


class Controller:
    def __init__(self,sharing,preview):
        self.sharing,self.preview=sharing,preview
        self.pending=None
        self.sender=""

    def open(self,folder):
        self.body=folder/"body"
        self.body.touch(mode=0o600)

    def timeout(self):
        return max(.01,self.pending[1]-time.monotonic()) if self.pending else None

    def attachment(self,key):
        if key.startswith("preview:"):
            p=self.preview
            with p.lock:
                if p.phase!="ready" or p.busy or p.generation!=int(key[8:]):raise ValueError
                name=p.photo.name
                fd=os.open(p.photo,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        else:
            place=self.sharing.own
            if key.startswith("other:Pacific-Hybrid/"):
                self.sharing.shared()
                place=self.sharing.other
            elif not key.startswith("local:"):raise ValueError
            path=key.removeprefix("local:").removeprefix("other:Pacific-Hybrid/")
            name=Path(path).name
            fd=place.file(path)[0]
        try:
            s=os.fstat(fd)
            if (not name.isprintable() or len(name)>140 or not stat.S_ISREG(s.st_mode) or s.st_uid!=os.getuid()
                or s.st_nlink!=1 or not 0<s.st_size<=LIMIT):raise ValueError
            with os.fdopen(fd,"rb",closefd=False) as stream:data=stream.read(LIMIT+1)
            if len(data)!=s.st_size or s.st_mtime_ns!=os.fstat(fd).st_mtime_ns:raise ValueError
            return name,data
        finally:os.close(fd)

    def prepare(self,to,subject,key):
        if not 0<len(subject)<=120 or not subject.isprintable():raise ValueError
        message=EmailMessage()
        message["From"]=self.sender
        message["To"]=address(to)
        message["Subject"]=subject
        message["Date"]=formatdate(localtime=True)
        message["Message-ID"]=make_msgid(domain="gmail.com")
        with self.body.open("rb") as f:body=f.read(BODY+1)
        if len(body)>BODY:raise ValueError
        text=body.decode()
        message.set_content(text)
        if key:
            name,data=self.attachment(key)
            kind=mimetypes.guess_type(name)[0] or "application/octet-stream"
            major,minor=kind.split("/",1)
            message.add_attachment(data,maintype=major,subtype=minor,filename=name)
            description=f"{name} ({len(data):,} bytes)"
        elif text.strip():description=f"Document text ({len(text):,} characters)"
        else:raise ValueError
        token=secrets.token_hex(16)
        self.pending=(token,time.monotonic()+120,message)
        return "\t".join(("review",self.sender,to,subject,description,token))+"\n"

    def handle(self,packet,stopped=lambda:False):
        prior,self.pending=self.pending,None
        if packet==b"timeout":return None
        def reply(text):return "mail\t"+self.sender+"\t"+text+"\n"
        try:
            verb,*args=packet.decode().split("\t")
            if stopped():return reply("Cancelled.")
            if verb=="cancel":return reply("Cancelled.")
            if os.getenv("PACIFIC_TEST")=="1":return reply("Test desktop. No access to Gmail or the keyring.")
            if verb=="save":
                sender,secret=args
                address(sender)
                secret=secret.replace(" ","")
                if not re.fullmatch("[a-zA-Z0-9]{16}",secret):raise ValueError
                gmail(sender,secret)
                if stopped():return reply("Cancelled.")
                keyring("store",sender+"\t"+secret)
                self.sender=sender
                return reply("Gmail verified. App password saved in the keyring.")
            if verb=="forget" and args==[self.sender] and self.sender:
                keyring("clear")
                self.sender=""
                return reply("Gmail removed from this desktop.")
            if verb=="refresh":
                self.sender=""
                self.sender,_=keyring("lookup")
                return reply("Ready to send via Gmail.")
            if verb=="prepare" and len(args)==3 and self.sender:return self.prepare(*args)
            if verb=="send" and prior and args==[prior[0]] and prior[1]>time.monotonic():
                sender,secret=keyring("lookup")
                if sender!=self.sender or prior[2]["From"]!=sender or stopped():raise ValueError
                gmail(sender,secret,prior[2])
                return reply("Gmail accepted the message.")
            return reply("Review the message again before sending.")
        except smtplib.SMTPAuthenticationError:return reply("Gmail rejected the sign-in. Check your app password.")
        except (OSError,subprocess.SubprocessError):
            if verb=="send":return reply("Delivery unconfirmed. Check Gmail Sent before retrying.")
            if verb=="refresh":return reply("Set up Gmail or unlock your keyring and refresh.")
            return reply("Check the keyring, connection and file access.")
        except (Problem,ValueError,TypeError):
            return reply("Check the address and choose one readable file up to 16 MiB.")
        finally:
            if packet.startswith(b"prepare\t"):self.body.write_bytes(b"")
