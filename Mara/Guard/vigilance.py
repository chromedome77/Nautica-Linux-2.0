"""Evidence rules always run before any optional model request."""
import subprocess
import brain

def update(s,old,now,repeat):
    rows=s["checks"]
    changed=old!=rows
    finding=any(row["status"]!="ok" for row in rows)
    if not finding:
        s.update(streak=0,advice="",focus="",consistent=False)
        return False
    s["streak"]=1 if changed else s["streak"]+1
    if changed or not s["consistent"]:
        try:s["consistent"]=repeat()
        except Exception:s["consistent"]=False
    options=brain.candidates(rows)
    if changed or s["focus"] not in options:
        s["focus"]=""
    s["advice"]=describe(s)
    urgent=any(r["priority"]=="urgent" for r in rows)
    if changed and s["alerts"] and (urgent or now-s["alerted"]>=3600):
        try:
            alert(urgent)
            s["alerted"]=now
        except (OSError,subprocess.SubprocessError):pass
    return bool(s["local"] and options and not s["focus"] and s["consistent"] and
          (changed or now-s["inference"]>=21600))

def describe(s):
    if not s["consistent"]:
        return "The second reading differed or failed. Review the evidence again."
    selected=s["focus"]
    options=brain.candidates(s["checks"])
    if not options:return brain.STEPS["retry"]
    key=selected or options[0]
    if any(row["priority"]=="unknown" and brain.GROUPS.get(row["title"])==key for row in s["checks"]):
        key="retry"
    lead="Gemma’s suggestion" if selected else "Suggested review"
    return f"{lead} · {brain.STEPS[key]}"

def advise(s,now):
    s["inference"]=now
    try:
        chosen=brain.choose(s)
        if chosen in brain.candidates(s["checks"]):s["focus"]=chosen
    except Exception:pass
    s["advice"]=describe(s)

def alert(urgent,diagnostic=False):
    subprocess.run(["/usr/bin/notify-send","--app-name=Mara","--urgency="+("critical" if urgent else "normal"),
        "--","Mara · System report" if diagnostic else ("Mara · Policy warning" if urgent else "Mara · Watch update"),
        "Review the latest local checks in Mara."],timeout=4,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
