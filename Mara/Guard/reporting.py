"""Gemma edits a brief by selecting supported observations and follow-ups. No generated claims."""
import json, time
import advisor, brain, compute

HOURS=6*3600
SYSTEM="""You are Mara, the owner's local Nautica OS sentinel. Give a non-fiction account for a developer who wants a dependable desktop, owner-approved changes, private browsing and local AI. Pick the strongest current lead, a second observation for context and a useful follow-up from the supplied choices. Prioritize immediate security, then failures affecting daily work. Consider tests when interpreting sandbox events. Distinguish missing evidence from healthy readings. Use only the offered IDs. No prose or tools."""

def timestamp(at):
    return time.strftime("%H:%M:%S",time.localtime(at))

def signature(s):
    # Counts and timestamps fluctuate in overlapping windows. Only a changed issue set merits another report.
    return sorted([f'{r["title"]}.{r["priority"]}' for r in s["checks"]] +
        [r["key"]+"."+r["level"] for r in s["diagnostics"]["cards"]] +
        [r["level"]+"."+r["title"] for r in s["reports"]["cards"]] +
        [str(s["reports"]["known"]),s["reference"],str(s["consistent"])])

def due(s,now):
    return (not s["journal"] or now-s["journal"][0]["at"]>=HOURS
            or s.get("reported")!=signature(s))

def security(s):
    signals=s["reports"]
    if not signals["known"]:
        return "I couldn’t read Nautica’s Security watch records."
    if signals["cards"]:
        return " ".join(r["title"]+". "+r["detail"] for r in signals["cards"])
    return "I found no matching remote sign-in, decoy or traffic alerts in Security watch for the last 30 minutes. That leaves other risks untested."

def configuration(s):
    rows=s["checks"]
    matched=sum(r["status"]=="ok" for r in rows)
    parts=[f"{matched} of {len(rows)} configuration checks matched my reference."]
    for r in rows:
        if r["status"]!="ok":
            if r["title"]=="Packages" and r["detail"]=="1 changed · pacific-native":
                parts.append("The only package difference I found was pacific-native.")
            else:parts.append(r["title"]+" · "+r["detail"].rstrip(".")+".")
        elif r["title"] in ("Update policy","Package sources"):
            parts.append("Automatic Arch installs were off, with an evening review scheduled." if r["title"]=="Update policy" else r["detail"])
    if matched!=len(rows):
        parts.append("A second pass returned the same results." if s["consistent"] else "I couldn’t confirm all readings on a second pass.")
    parts.extend(t for t in s["diagnostics"]["readings"] if t.startswith("Installed desktop package"))
    return " ".join(parts)

def options(s):
    # No raw package names, notes, previous writing, mail, URLs, unit names or log text in the prompt.
    choices={}
    headlines={advisor.HEADLINES["packages"]:"A package change needs your review",
               advisor.HEADLINES["login"]:"Your login apps changed"}
    for r in advisor.cards(s):
        key=r.get("key")
        if not key:key="item"+str(len(choices)+1)
        choices[key]=(r["level"],headlines.get(r["title"],r["title"].rstrip(".?")),r["step"])
    choices["security"]=("info","Security watch coverage","Review unfamiliar sign-ins in Nautica AI under Critical.")
    choices["control"]=("info","Your control over updates","Review software changes before accepting a new reference.")
    if not s["reports"]["known"]:
        choices["security"]=("review","Security watch records unavailable","Recheck Security watch before drawing a conclusion about sign-ins.")
    if any(k.endswith(".extension") for k in choices) and any(k.endswith(".sandbox") for k in choices):
        choices["tests"]=("review","Extension limits and SIGSYS reports in the same window",
            "Compare the times with extension tests. Check again after 30 minutes without tests to see which events recur.")
    return choices

def plan(s,choices,model):
    top=next([k for k,v in choices.items() if v[0]==rank] for rank in ("urgent","review","info")
             if any(v[0]==rank for v in choices.values()))
    lead=top[0]
    context=next(k for k in choices if k!=lead)
    if not model:return lead,context,lead,"Local rules"
    fields={"lead":top,"context":list(choices),"follow":top}
    schema=dict(type="object",properties={key:dict(type="string",enum=ids) for key,ids in fields.items()},
                required=list(fields),additionalProperties=False)
    data=dict(choices=choices,configuration={brain.GROUPS[r["title"]]:r["priority"]
              for r in s["checks"] if r["title"] in brain.GROUPS},security_records=s["reports"]["known"],
              counts_last_30_minutes={r["key"]:r["count"] for r in s["diagnostics"]["cards"] if "count" in r},
              instructions="Choose a different context from the lead. Prefer a follow-up that checks a likely cause.")
    try:
        raw=compute.generate(s,SYSTEM,json.dumps(data),schema)
        if len(raw)>512:raise ValueError
        ids=json.loads(raw)
        if not isinstance(ids,dict) or set(ids)!=set(fields) or any(ids[k] not in fields[k] for k in fields):raise ValueError
        by={compute.LARGE:"Gemma 4 26B",compute.SMALL:"Gemma 4 12B"}[s["lastModel"]]
        lead=ids["lead"]
        context=ids["context"] if ids["context"]!=lead else next(k for k in choices if k!=lead)
        return lead,context,ids["follow"],by
    except (KeyError,ValueError,TypeError,OSError,RecursionError):
        return lead,context,lead,"Local rules"

def compose(s,now,model=True):
    choices=options(s)
    m=s["compute"]
    capacity=f"GPU memory free before this report · {m['free']/1024:.1f} of {m['total']/1024:.1f} GiB." if m["total"] else "No GPU memory reading."
    lead,context,follow,by=plan(s,choices,model and s["local"])
    diag=s["diagnostics"]
    details=[]
    def section(title,text):
        details.append(dict(title=title,text=text))
    section("Security",security(s))
    section("Changes and approvals",configuration(s))
    log=[]
    for r in diag["cards"]:
        last=" Last record at "+timestamp(r["last"])+"." if r.get("last") else ""
        observation=r["title"]+" · "+r["detail"]+last
        if r["key"].endswith(".script"):observation+=" These names also occur in Nautica’s crash tests."
        if r["key"]!=follow and r["level"]=="urgent":observation+=" "+r["step"]
        log.append(observation)
    section("Stability", "\n".join(log) if log else "I found no matching fault patterns in the available readings.")
    section("Readings","\n".join([t for t in diag["readings"] if not t.startswith("Installed desktop package")]+[capacity]))
    title=choices[lead][1]
    if choices[lead][0]=="info":title="Nautica OS check-in"
    summary=choices[lead][2]
    if follow!=lead:summary+="\n"+choices[follow][2]
    elif context!=lead and choices[context][0]!="info":summary+="\n"+choices[context][1]+"."
    if diag["gaps"]:summary+="\nSome readings are incomplete."
    s["journal"].insert(0,dict(kind="report",at=now,title=title,by=by,text=summary,sections=details))
    del s["journal"][28:]
    s["reported"]=signature(s)
