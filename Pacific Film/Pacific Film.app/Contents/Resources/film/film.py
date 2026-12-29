"""Films the showcase: every scene in scenes.py on a fresh private Pacific-Native, one after another, without a person.

    film.py [--draft] [--cut] [SCENE ...]      --cut edits the last takes again without filming

Every take is cut by itself: where nothing moves for longer than KEEP, the rest of the pause goes. Writes clips/NAME.mp4, Pacific-Native.mp4 and scenes.json (beside this folder, or in $FILM_TO): captions, and the place and moment of every click the viewer can
do in the player. A contact sheet per scene goes to $FILM_OUT, to check a take at a glance.
One hidden desktop at a time uses the graphics card (GPU test limit). The desktop runs under the name “pacific”:
the system's own user list is only replaced inside this process' mount namespace.
"""
import json, math, os, pwd, re, shutil, signal, subprocess, sys, tempfile, time
from pathlib import Path
HERE = Path(__file__).resolve().parent
OUT = Path(os.environ.get("FILM_OUT") or tempfile.gettempdir()+"/pacific-film")
TO = Path(os.environ.get("FILM_TO") or HERE.parent)        # where clips, captions and the film go
W, H = 1920, 1080
KEEP = .6                                                   # seconds of stillness that stay, enough to read the picture
RECORD = next((p for p in (Path(os.environ.get("PACIFIC_RECORD","/nowhere")),HERE/"pacific-record",HERE.parents[3]/"build/pacific-record") if p.is_file()),None)

if "FILM_INSIDE" not in os.environ:
    me = pwd.getpwuid(os.getuid())
    with tempfile.NamedTemporaryFile("w",suffix="-passwd") as f:
        f.write(re.sub(rf"(?m)^{re.escape(me.pw_name)}:.*$",f"pacific:x:{me.pw_uid}:{me.pw_gid}:Pacific:/home/pacific:/bin/bash",Path("/etc/passwd").read_text())); f.flush()
        sys.exit(subprocess.call(["bwrap","--dev-bind","/","/","--ro-bind",f.name,"/etc/passwd",sys.executable,__file__,*sys.argv[1:]],
                                 env={**os.environ,"FILM_INSIDE":"1","USER":"pacific","LOGNAME":"pacific"}))

sys.path[:0] = [str(HERE.parent), os.environ.get("PACIFIC_KIT","/usr/lib/pacific-shell")]
from pacificpilot import native
import props, scenes
INSTALLED = Path("/usr/lib/pacific-native")
native.native_folder = lambda _: INSTALLED                  # the package has no Swift source beside it, which the check asks for
popen = subprocess.Popen


def desktop(settings):
    def furnished(*a, **k):                                  # files go in after the home folder exists, before the desktop reads it
        if a and a[0][:1] == ["dbus-run-session"]:
            props.furnish(Path(k["env"]["HOME"]))
        return popen(*a, **k)
    native.subprocess.Popen = furnished
    wait, native.NativeSandbox.__call__ = native.NativeSandbox.__call__, lambda d, do, **o: d.hands(do,**({**o,"seconds":1.5} if do == "wait" else o))
    try:
        return native.NativeSandbox(INSTALLED,W,H,software=False,settings=settings)
    finally:
        native.subprocess.Popen, native.NativeSandbox.__call__ = popen, wait


class Actor:
    """A person's hand with a stopwatch. Times are fixed, so every take is the same."""
    def __init__(self, d): self.d, self.at, self.marks, self.t0 = d, (W/2,H*.62), [], time.monotonic()
    def now(self): return round(time.monotonic()-self.t0,2)
    def rest(self, s): time.sleep(s)
    def say(self, text): self.marks.append({"t":self.now(),"say":text})
    def move(self, x, y, s=None):
        far = math.dist(self.at,(x,y))
        if far > 1: self.d("move",x=x,y=y,seconds=s or min(.75,.22+far/2200))
        self.at = (x,y)
    def click(self, x, y, label=None, rest=.55, size=64, s=None, **o):
        """With a label, the viewer can do this click themselves."""
        self.move(x,y,s)
        if label: self.marks.append({"t":self.now(),"hit":[x,y,size],"label":label})
        time.sleep(.12); self.d("click",x=x,y=y,**o); time.sleep(rest)
    def corner(self, x, y, label, rest=1.1):
        near = (min(max(x,150),W-150),min(max(y,130),H-130))
        self.move(*near); self.marks.append({"t":self.now(),"hit":[min(max(x,45),W-45),min(max(y,45),H-45),90],"label":label})
        time.sleep(.1); self.move(x,y,.3); time.sleep(rest)
    def drag(self, x, y, tx, ty, s=.7, rest=.4):
        self.move(x,y); self.d("drag",x=x,y=y,to_x=tx,to_y=ty,seconds=s); self.at = (tx,ty); time.sleep(rest)
    def slide(self, y, *stops):
        """Hold a slider and visit several places before letting go, because the window may move with the Dock."""
        self.move(stops[0],y); self.d("drag",x=stops[0],y=y,to_x=stops[1],to_y=y,seconds=.7,drop=False)
        for x in stops[2:]: self.d("move",x=x,y=y,seconds=.8)
        self.d("release"); self.at = (stops[-1],y); time.sleep(.3)
    def scroll(self, clicks, rest=.4):
        for _ in range(abs(clicks)): self.d("scroll",x=self.at[0],y=self.at[1],clicks=1 if clicks > 0 else -1)
        time.sleep(rest)
    def key(self, keys, rest=.5, times=1): self.d("key",keys=keys,times=times); time.sleep(rest)
    def type(self, text, rest=.4, pace=.06):
        for word in re.findall(r"\S+\s*|\s+",text): self.d("type",text=word); time.sleep(pace)
        time.sleep(rest)
    def spotlight(self, text, rest=.9): self.key("ctrl+space",.4); self.type(text,.45); self.key("Return",rest)


def shoot(name, scene, draft):
    d = desktop(getattr(scene,"settings",{}))
    raw = OUT/f"{name}.raw.mp4"
    try:
        a = Actor(d)
        if hasattr(scene,"before"): scene.before(a); a.rest(.4)
        d("move",x=a.at[0],y=a.at[1]); a.move(W/2,H*.62,.2); a.rest(.4)
        env = {"PATH":"/usr/bin","HOME":str(Path.home()),"XDG_RUNTIME_DIR":str(d.run),"WAYLAND_DISPLAY":"wayland-0"}
        r = popen([str(RECORD),"--codec","h264","--fps","60",str(raw)],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        first = r.stdout.readline()
        if not first.startswith("recording"): raise RuntimeError("Recorder: "+first+r.stdout.read())
        a.t0 = time.monotonic(); a.rest(.5)
        scene(a)
        a.rest(.5); length = a.now(); r.send_signal(signal.SIGINT); r.wait(15)
    finally:
        d.stop()
    (OUT/f"{name}.take.json").write_text(json.dumps({"length":length,"marks":a.marks}))
    return cut(name,scene,draft)


def still_parts(raw, length):
    """Which of the 60 pictures a second can go. A blinking text cursor is stillness; a moving pointer isn't."""
    import numpy as np
    w, h = 960, 540
    p = popen(["ffmpeg","-v","error","-i",str(raw),"-vf",f"fps=60,tpad=stop_mode=clone:stop_duration=9,scale={w}:{h}:flags=area,format=gray","-t",str(length),"-f","rawvideo","-"],stdout=subprocess.PIPE)
    def same(moved):
        if not moved.any(): return True
        rows, columns = np.flatnonzero(moved.any(1)), np.flatnonzero(moved.any(0))
        return columns[-1]-columns[0] < 3 and rows[-1]-rows[0] < 20      # a text cursor is thin, a pointer isn't
    last, idle, keep = None, 0, []
    while len(data := p.stdout.read(w*h)) == w*h:
        now = np.frombuffer(data,np.uint8).reshape(h,w).astype(np.int16)
        idle = idle+1 if last is not None and same(np.abs(now-last) > 9) else 0
        last = now; keep.append(idle <= KEEP*60)
    p.wait()
    return keep


def cut(name, scene, draft):
    raw, take = OUT/f"{name}.raw.mp4", json.loads((OUT/f"{name}.take.json").read_text())
    keep = still_parts(raw,take["length"])
    kept = [0]
    for k in keep: kept.append(kept[-1]+k)                   # old picture number -> new one
    spans, start = [], None
    for i, k in enumerate([*keep,False]):
        if k and start is None: start = i
        elif not k and start is not None: spans.append((start,i-1)); start = None
    marks = [{**m,"t":round(kept[min(len(keep),round(m["t"]*60))]/60,2)} for m in take["marks"]]
    length = round(kept[-1]/60,2)
    clips = TO/"clips"; clips.mkdir(exist_ok=True)
    clip = clips/f"{name}.mp4"
    # pacific-record swaps red and blue on this hidden desktop, so the planes are swapped back. Key frames only where the player stops.
    chain = f"fps=60,tpad=stop_mode=clone:stop_duration=9,select='{'+'.join(f'between(n,{a},{b})' for a,b in spans)}',setpts=N/60/TB,format=gbrp,shuffleplanes=0:2:1,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"
    script = OUT/f"{name}.filter"; script.write_text(chain)
    subprocess.run(["ffmpeg","-v","error","-y","-i",raw,"-/filter:v",script,"-r","60","-an","-c:v","libx264","-preset","veryfast" if draft else "slow","-crf","22","-g","600","-force_key_frames",",".join(["0",*(str(m["t"]) for m in marks)]),
                    "-color_primaries","bt709","-color_trc","bt709","-colorspace","bt709","-movflags","+faststart",clip],check=True)
    sheet(clip,length,OUT/f"{name}.jpg")
    return {"id":name,"title":scene.title,"about":scene.__doc__.strip(),"length":length,"filmed":take["length"],"marks":marks}


def join(book):
    """One film of all scenes with burnt-in captions and chapters, for people who only want to watch."""
    clips = TO/"clips"
    clock = lambda t: f"{int(t//3600)}:{int(t//60)%60:02}:{t%60:05.2f}"
    lines, chapters, at = [], [";FFMETADATA1","title=Pacific-Native"], 0
    for s in book:
        lines.append(f"Dialogue: 1,{clock(at)},{clock(at+min(3.2,s['length']))},Title,,0,0,0,,{{\\fad(200,300)}}{s['title']}")
        says = [m for m in s["marks"] if "say" in m]
        for m, after in zip(says,[*says[1:],{"t":s["length"]}]):
            lines.append(f"Dialogue: 0,{clock(at+m['t'])},{clock(at+max(after['t'],m['t']+.4)-.02)},Say,,0,0,0,,{{\\fad(120,80)}}{m['say']}")
        chapters += ["[CHAPTER]","TIMEBASE=1/1000",f"START={at*1000:.0f}",f"END={(at+s['length'])*1000:.0f}","title="+s["title"]]; at += s["length"]
    (OUT/"film.ass").write_text(f"""[Script Info]
PlayResX: {W}
PlayResY: {H}
[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, BackColour, Bold, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV
Style: Title,Inter Display,54,&H00FFFFFF,&H64201008,&H64201008,-1,1,2,2,1,48,48,92
Style: Say,Inter,30,&H00FFFFFF,&H64201008,&H64201008,0,1,2,2,1,50,1200,40
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""+"\n".join(lines)+"\n")
    (OUT/"chapters.txt").write_text("\n".join(chapters)+"\n")
    (OUT/"list.txt").write_text("".join(f"file '{clips/s['id']}.mp4'\n" for s in book))
    subprocess.run(["ffmpeg","-v","error","-y","-f","concat","-safe","0","-i",OUT/"list.txt","-i",OUT/"chapters.txt","-map_metadata","1","-map","0:v","-vf",f"ass={OUT/'film.ass'}",
                    "-c:v","libx264","-preset","slow","-crf","22","-pix_fmt","yuv420p","-movflags","+faststart",TO/"Pacific-Native.mp4"],check=True)


def sheet(clip, length, path, step=1.2, columns=5, w=384, h=216):
    """A picture every 1.2 seconds."""
    n = max(1,int(length/step))
    subprocess.run(["ffmpeg","-v","error","-y","-i",clip,"-vf",f"fps=1/{step},scale={w}:{h},tile={columns}x{-(-n//columns)}","-frames:v","1",path],check=True)


def main():
    if RECORD is None: sys.exit("pacific-record is missing. Run the Pacific Film build script first, or name it in PACIFIC_RECORD.")
    TO.mkdir(parents=True,exist_ok=True)
    if TO != HERE.parent:
        shutil.copy(HERE.parent/"index.html", TO/"index.html")
    args = [a for a in sys.argv[1:] if a[:2] != "--"]
    OUT.mkdir(parents=True,exist_ok=True)
    book = TO/"scenes.json"
    done = {s["id"]:s for s in json.loads(book.read_text())} if book.is_file() else {}
    failed = False
    for name in args or scenes.ORDER:
        begun = time.monotonic()
        try:
            done[name] = (cut if "--cut" in sys.argv else shoot)(name,getattr(scenes,name),"--draft" in sys.argv)
            print(f"{name}: {done[name]['filmed']:.0f} s, cut to {done[name]['length']:.0f} s, done in {time.monotonic()-begun:.0f} s",flush=True)
        except Exception as e:
            failed = True; print(f"{name}: FAILED {type(e).__name__}: {e}",flush=True)
        book.write_text(json.dumps([done[n] for n in scenes.ORDER if n in done],indent=1,ensure_ascii=False)+"\n")
    (TO/"scenes.js").write_text("const SCENES="+book.read_text())      # a page opened from a folder may not fetch JSON
    if not args or "--join" in sys.argv: join([done[n] for n in scenes.ORDER if n in done])
    return failed


sys.exit(main())
