"""Temporary pipe, held open by the service only while the Swift app connects."""
import os,select
import sender,correspondence

def start(ui,s,now,save,announce):
    name=".connect-"+s["receipt"]
    os.mkfifo(name,0o600,dir_fd=ui)
    try:
        fd=os.open(name,os.O_RDWR|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=ui)
        try:
            announce("Private input ready")
            if not select.select([fd],[],[],20)[0]:raise ValueError
            secret=os.read(fd,64).decode("ascii")
        finally:os.close(fd)
        announce("Checking Gmail")
        owner=sender.receivemail._credentials()[0]
        pair=sender._secondary(owner,s["senderAddress"],secret)
        sender._verify(*pair)
        sender._keyring(pair)
        sender._marker(create=True)
        del secret,pair
        s.update(connected=True,replies=False,message="Second account verified.")
    except Exception:
        s["message"]="Couldn’t connect. Check the app password and keyring."
        return
    finally:os.unlink(name,dir_fd=ui)
    announce("Starting private Q&A")
    correspondence.poll(s,now,save,True)
    s["message"]=s["threadStatus"]
