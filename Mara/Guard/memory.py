"""Mara's finite memory. Old details become labels rather than copies of prose."""
import re

DAY=86400
TOPICS={
    "Control and choice":"control choice permission own owner approval freedom independent independence privacy private",
    "Making and repair":"make making fix repair mend replace improve build design better restore test",
    "Security and trust":"safe safety secure security threat check source signature guard update audit trust disguise",
    "Desktop design":"swift nautica desktop interface compact app apps package macos linux computer terminal",
    "Stories and company":"poem story stories company companion love club pencil pencils mara poetry friends friend",
    "Learning and memory":"learn study research remember memory idea ideas question knowledge history curious",
    "Harbour life":"tide tides sea harbour harbor boat ferry garden vines vine lighthouse clocks clock",
}
def now_theme(text):
    words=set(re.findall('[a-z]+',text.casefold()))
    hits=sorted(((len(words.intersection(keys.split())),tag) for tag,keys in TOPICS.items()),reverse=True)
    return [tag for n,tag in hits[:2] if n] or ["Other interests"]

def age(s,now):
    weights=s["weights"]
    recent=[]
    for note in s["notes"]:
        if now-note["at"]<7*DAY and len(recent)<32:
            recent.append(note)
            continue
        t=note["at"]
        for topic in now_theme(note["text"]):
            count,last=weights.get(topic,[0,t])
            epoch=max(last,t)
            weights[topic]=[count*2**((last-epoch)/(30*DAY))+2**((t-epoch)/(30*DAY)),epoch]
    s["notes"]=recent
    s["weights"]={k:v for k,v in weights.items() if now-v[1]<90*DAY}
    archive=s.get("stories",[])+[e for e in s["journal"] if e.get("kind")!="report"]
    s["stories"]=[e for e in archive if now-e["at"]<7*DAY][:28]
    s["journal"]=[e for e in s["journal"] if e.get("kind")=="report" and now-e["at"]<7*DAY][:28]
    s["events"]=[e for e in s["events"] if now-e["at"]<7*DAY][:48]

def themes(s,now):
    weights={k:n*2**(min(0,t-now)/(30*DAY)) for k,(n,t) in s['weights'].items()}
    for note in s["notes"]:
        for label in now_theme(note["text"]):
            weights[label]=weights.get(label,0)+2**(min(0,note["at"]-now)/(30*DAY))
    return sorted(weights,key=weights.get,reverse=True)
