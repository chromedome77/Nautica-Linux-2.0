#!/usr/bin/python3 -IB
"""Only the latest reply to a private, one-use message ID can request a fixed summary."""
import imaplib,json,os,re,secrets,smtplib,ssl,sys,time
from pathlib import Path
from email import policy
from email.parser import BytesParser
from email.message import EmailMessage
from email.utils import formatdate
sys.path.insert(0,str(Path(__file__).resolve().parent))
if __package__:
    from . import answers,sender,topics
else:
    import answers,sender,topics

SUBJECT="Mara · Ask about Nautica"
GUIDE=("Reply to this latest message with Watch, GPU, Updates, Memory or Status. "
       "You can ask in plain English. I check for replies every 15 minutes while the local watch is running. "
       "Only the latest reply is answered. I cannot run commands, install software or retrieve private files by email.")
INTRO="Your private Nautica Q&A thread is ready. Try asking which Gemma can run on your GPU.\n\n"+GUIDE

def context():
    ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.minimum_version=ssl.TLSVersion.TLSv1_2
    ctx.load_verify_locations("/etc/ssl/cert.pem")
    return ctx

def send(account,title,text,identifier,parent="",root=""):
    owner,origin,password=account
    msg=EmailMessage()
    msg["To"]=owner
    msg["From"]=origin
    msg["Subject"]=title
    msg["Date"]=formatdate(localtime=True)
    msg["Message-ID"]=identifier
    msg["Auto-Submitted"]="auto-replied" if parent else "auto-generated"
    if parent:
        msg["In-Reply-To"]=parent
        msg["References"]=root+" "+parent
    msg.set_content(text)
    with smtplib.SMTP_SSL("smtp.gmail.com",465,timeout=14,context=context(),local_hostname="localhost") as server:
        server.login(origin,password)
        if server.send_message(msg,from_addr=origin,to_addrs=[owner]):raise ValueError

def fresh():
    return "<mara."+secrets.token_hex(24)+"@gmail.com>"

def one(msg,field,expected):
    values=msg.get_all(field,[])
    if len(values)!=1:return False
    addresses=values[0].addresses
    return len(addresses)==1 and addresses[0].addr_spec.casefold()==expected.casefold()

def extract(raw,owner,origin,expected):
    if len(raw)>65536:return None
    m=BytesParser(policy=policy.default).parsebytes(raw)
    if (not one(m,"From",owner) or not one(m,"To",origin) or m.get("Cc") or m.get("List-ID") or
            m.get("Precedence") or m.get("Auto-Submitted","no").casefold()!="no" or
            m.get_all("In-Reply-To")!=[expected] or len(m.get_all("Message-ID",[]))!=1):return None
    parent=str(m["Message-ID"])
    if not re.fullmatch(r"<[a-zA-Z0-9._+=-]{6,150}@[a-zA-Z0-9.-]{1,128}>",parent):return None
    part=m.get_body(preferencelist=("plain",))
    if part is None or part.get_filename() or part.get_content_disposition()=="attachment":return None
    return parent,topics.select(part.get_content()[:1600])

def incoming(account,expected):
    if not re.fullmatch(r"<mara\.[a-f0-9]{48}@gmail\.com>",expected):raise ValueError
    owner,origin,password=account
    with imaplib.IMAP4_SSL("imap.gmail.com",993,ssl_context=context(),timeout=14) as mailbox:
        mailbox.login(origin,password)
        status,_=mailbox.select("INBOX",readonly=True)
        if status!="OK":raise ValueError
        status,data=mailbox.uid("SEARCH",None,"HEADER","In-Reply-To",'"'+expected+'"')
        if status!="OK":raise ValueError
        for uid in reversed(data[0].split()[-5:]):
            if not re.fullmatch(rb"[1-9][0-9]{0,9}",uid):continue
            status,rows=mailbox.uid("FETCH",uid,"(UID BODY.PEEK[]<0.65536>)")
            if status!="OK":continue
            for row in rows:
                if isinstance(row,tuple):
                    found=extract(row[1],owner,origin,expected)
                    if found:return found

def poll(s,now,save,begin=False):
    if s["paused"] or (not begin and not s.get("replies")):return
    try:
        credentials=sender.accounts()
        if not begin:
            if s["secondary"]!=sender.configured():
                s["threadStatus"]="Sender changed. Start a new thread."
                return
            found=incoming(credentials,s["thread"])
            if not found:
                s["threadStatus"]="Watching the latest Q&A message for a reply."
                return
            parent,selected=found
            bodies=[q["title"]+"\n"+q["body"] for q in answers.items(s) if q["name"] in selected]
            text="\n\n".join(bodies) or "I couldn't match that question to a supported topic."
            text+="\n\n"+GUIDE
        else:
            parent,text="",INTRO
        # Consume before SMTP. An uncertain delivery must never trigger an automatic repeat.
        s.update(thread=fresh(),replies=False,secondary=sender.configured(),threadStatus="Delivery unconfirmed. Check Sent.")
        if begin:s["rootThread"]=s["thread"]
        save()
        send(credentials,("Re: " if parent else "")+SUBJECT,text,s["thread"],parent,s["rootThread"])
        s.update(replies=True,threadStatus="Answer sent. Reply to the latest message." if parent else "Q&A started. Reply to the latest message.")
    except Exception:
        s["threadStatus"]="Mail check unavailable. I’ll retry next time." if s.get("replies") else "Delivery unconfirmed. Check Sent before restarting."

def cli(argv):
    import heartbeat as h,fcntl
    if argv==["--setup"]:
        if sender.setup()!=0:return 1
    elif argv!=["--start"]:
        print("mara-sender --setup   Add a second Gmail account and start a new Q&A thread.\nmara-sender --start   Send one new invitation from the current account.")
        return 1
    home=Path.home()
    fd=h.folder(home,h.PRIVATE)
    try:
        fcntl.flock(fd,fcntl.LOCK_EX)
        s=h.load(fd,"state.json",None)
        if not s or s["paused"]:
            print("Resume Mara first.")
            return 1
        def save():h.save(fd,"state.json",s)
        now=int(time.time())
        poll(s,now,save,True)
        save()
        ui=h.folder(home,h.MAILBOX)
        try:h.publish(ui,s,now)
        finally:os.close(ui)
        print(s["threadStatus"])
        return int(not s["replies"])
    finally:os.close(fd)
if __name__=="__main__":
    os.umask(0o077)
    raise SystemExit(cli(sys.argv[1:]))
