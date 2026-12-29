from pathlib import Path
import sys, time, os
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import heartbeat as h
home=Path(sys.argv[1])
assert str(home).startswith("/tmp/pacific-pilot-") and home.name=="home"
now=int(time.time())
if len(sys.argv)==2:
    s=h.initial()
    s.update(local=False,online=False,alerts=False,email=False,notes=[dict(at=now,text="Prefer compact controls and an independent desktop.")])
    s["news"].update(checked=now,attempted=now,title="Test announcement for a package transition",excerpt="This is a test item.",date="2026-12-24",error=False,url="https://archlinux.org/news/test/")
    fd=h.folder(home,h.PRIVATE)
    h.save(fd,"state.json",s)
    os.close(fd)
h.diagnostics.scan=lambda home,now:dict(gaps=[],readings=["System journal · 7 records at warning level or higher.","User journal · 2 records at warning level or higher.","RAM available · 20.0 of 32.0 GiB."],cards=[
    dict(h.diagnostics.card("system.chromium","review","Chromium crash reports","System journal · 1 in 30 minutes.","Check whether a tab stopped responding at that time."),last=now-200)])
h.advisor.signals.recent=lambda *_:dict(known=True,latest=0,cards=[])
h.watch.scan=lambda home,old: dict(baseline={},observed={},checks=[
    dict(title=a,status=b,detail=c,priority=dict(ok='routine',changed='review',unknown='unknown')[b]) for a,b,c in [
    ("Package sources","ok","3 repositories · HTTPS and trusted package signatures required."),
    ("Login apps","changed","1 added · sample-app"),
    ("System services","unknown","Could not verify this check. Previous reference kept."),
    ("Update policy","ok","Arch auto-install off · evening review configured."),
    ("Packages","ok","1,305 installed · 17 outside repository indexes.")]])
h.requests_ui.receive=lambda uid:[dict(uid="123",subject="Sunday Club · Workshop plan",sender="Example sender",date="Today",body="Meet at the old clock with two pencils." if uid else "")]
h.answers.notify_owner._deliver=lambda *a:False
h.requests_ui.advisor.deliver=lambda *a:None
s=h.run(home,now)
print(s["message"],s["paused"],len(s["notes"]))
