"""Local model. Both tasks get a fixed prompt, no tools, and separate outputs."""
import json
import compute

GROUPS={"Package sources":"sources","Login apps":"login","System services":"services",
        "Update policy":"updates","Packages":"packages"}
STEPS={
    "sources":"Compare the repository, mirror and signature settings with your last approved changes.",
    "login":"Check whether a recent app install explains the login entry.",
    "services":"Compare the changed startup units with the last planned update.",
    "updates":"Review the approval gate and automatic installation settings first.",
    "packages":"Compare package changes against the installation log and expected publishers.",
    "retry":"Recheck after any installation finishes. A missing reading leaves a gap in the watch."
}
ORDER=("urgent","review","unknown")
def candidates(rows):
    for rank in ORDER:
        eligible=[GROUPS[r["title"]] for r in rows if r["title"] in GROUPS and r["priority"]==rank]
        if eligible:return eligible
    return []

def choose(s):
    rows,streak=s['checks'],s['streak']
    eligible=candidates(rows)
    if not eligible:return ""
    statuses={GROUPS[r["title"]]:r["priority"] for r in rows
        if r["title"] in GROUPS and r["priority"] in (*ORDER,"routine")}
    facts=dict(signals=statuses,consecutive_checks=min(99,streak))
    schema={"type":"object","properties":{"first":{"type":"string","enum":eligible}},
            "required":["first"],"additionalProperties":False}
    result=compute.generate(s,"Prioritize one local inspection. Consider related changes in software provenance, startup and owner approval. Unknown means no reading. Return only one eligible id in the first field.",
                    json.dumps(facts),schema)
    if not result or len(result)>96:return ""
    parsed=json.loads(result)
    if isinstance(parsed,dict) and set(parsed)=={"first"} and parsed["first"] in eligible:
        return parsed["first"]
    return ""
