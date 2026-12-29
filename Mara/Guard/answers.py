"""Preview and delivery use the same bounded, evidence-only content."""
import hashlib, time
import notify_owner

def items(s):
    stamp=time.strftime("%b %d, %Y at %H:%M %Z",time.localtime(s["heartbeat"])) if s["heartbeat"] else "No reading"
    rows=s["checks"]
    changed=sum(row["status"]=="changed" for row in rows)
    missing=sum(row["status"]=="unknown" for row in rows)
    records=s["reports"]
    m=s["compute"]
    engine={"gemma4:26b-a4b-it-qat":"26B with system RAM","gemma4:12b":"12B"}.get(m["model"],"Fixed local rules")
    update=next((r["status"] for r in rows if r["title"]=="Update policy"),"unknown")
    outlook={"ok":"Automatic Arch installs were off and the evening review was configured.",
        "changed":"The last update check needs review. Check the approval gate and evening schedule.",
        "unknown":"The watch could not verify the update policy."}[update]
    security=(f"Nautica AI recorded {len(records['cards'])} kinds of security events during the preceding 30 minutes."
        if records["known"] else "Nautica AI security records were unavailable.")
    hardware=(f"{m['free']/1024:.1f} of {m['total']/1024:.1f} GiB of VRAM were free before model use. "
        if m["total"] else "No current VRAM reading. ")
    out=[]
    for name,title,body in (
        ("Watch","What changed on my computer?", f"{len(rows)} configuration checks. Changes requiring review · {changed}. Unverified · {missing}. "+security+" Open Mara for details."),
        ("GPU","Which Gemma can run?", hardware+"Selection at the last check — "+engine+". Steam limits Mara to 12B. Both models wait if there is too little free VRAM."),
        ("Updates","Who approves updates?",outlook+" Mara can report a change. Only the owner can approve a new reference."),
        ("Memory","What does Mara keep?","Up to 32 notes stay for seven days. Broader themes lose half their weight every 30 days and expire after 90 days without a mention. Mail stays outside this memory.")):
        text=body+"\n\nLast check · "+stamp
        out.append(dict(name=name,title=title,body=text,token=hashlib.sha256((title+text).encode()).hexdigest()))
    return out

def deliver(s,request,now):
    if s["paused"]:return "Resume the watch to send."
    if now-s.get("sentAnswer",0)<60:return "Wait a minute before emailing another answer."
    selected=next((row for row in items(s) if row["token"]==request),None)
    if not selected:return "The reading changed. Review the new answer first."
    s["sentAnswer"]=now
    if notify_owner._deliver("Mara · "+selected["title"],selected["body"],False,"Mara-answer.txt"):
        return "Answer sent through emailme."
    return "Delivery unconfirmed. Check Sent before retrying."
