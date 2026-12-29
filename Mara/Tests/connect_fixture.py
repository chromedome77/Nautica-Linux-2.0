import sys,time,os
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import heartbeat as h,sender
home=Path(sys.argv[1])
assert str(home).startswith('/tmp/pacific-pilot-') and home.name=='home'
if len(sys.argv)==2:
    fd=h.folder(home,h.PRIVATE)
    h.save(fd,"sender.json",dict(address="example.sender@gmail.com"))
    os.close(fd)
    os.close(h.folder(home,h.MAILBOX))
    (home/h.MAILBOX/"request.json").write_text('{"id":"fixture","action":"email","value":"off"}')
else:
    sender.receivemail._credentials=lambda:("example.owner@gmail.com","")
    def verify(address,secret):
        print("Dummy reached verification",secret=="abcdefghijklmnop",flush=True)
        raise sender.SenderError
    sender._verify=verify
    assert (home/h.MAILBOX/"request.json").exists()
s=h.run(home,int(time.time()))
print(s["message"])
