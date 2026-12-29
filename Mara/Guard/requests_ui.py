"""User-initiated operations. No inbox content in the watch state or journal."""
import os,re
import advisor,preflight

def receive(value):
    if value and not re.fullmatch("[1-9][0-9]{0,9}",value):raise ValueError
    from receivemail import inbox
    return inbox(value)

def service(ui,s,request,now,save):
    try:os.unlink("response.json",dir_fd=ui)
    except FileNotFoundError:pass
    if not request:return
    action,value=request.get("action"),request.get("value","")
    if not isinstance(value,str) or len(value)>1600 or not isinstance(action,str):return
    reply=dict(id=s["receipt"],mail=[],advice=[])
    if action=="inbox":
        try:
            reply["mail"]=receive(value)
            s["message"]="Inbox read without marking mail." if reply["mail"] else "No messages found."
        except Exception:s["message"]="Inbox unavailable. Check your emailme sign-in."
    elif action=="review":
        reply["advice"]=[preflight.review(value.strip())]
        s["message"]="Checked locally."
    elif action=="research":
        if s["paused"] or not s["online"]:
            s["message"]="Resume the watch and enable online research first."
        elif now-s["queried"]<10:
            s["message"]="Wait a few seconds between public lookups."
        else:
            s["queried"]=now
            reply["advice"]=[advisor.research(value.strip())]
            s["message"]="Research complete."
    elif action=="demo":
        reply["advice"]=[preflight.review("https://example.invalid/document.pdf.exe"),
             dict(level="review",title="Someone may be trying to sign in.",
                  detail="Five remote sign-ins failed. An old password on another device can also explain repeated failures.",
                  step="Look for a successful sign-in you don’t recognize in Nautica AI → Critical.")]
        s["message"]="Fictional examples only."
    else:return
    save(ui,"response.json",reply)
