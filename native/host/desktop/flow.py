"""Run a compact, bounded desktop program through Pacific Pilot."""
import argparse,base64,io,json,os,re,shlex,sys,tempfile,time,zlib
from pathlib import Path

# Parse the entire program before the first press, including untaken branches.
COMMANDS={"click":("x","y"),"move":("x","y"),"scroll":("x","y","clicks"),"drag":("x","y","to_x","to_y"),
          "key":("keys",),"type":("text",),"press":("id",),"window":("window","action"),"open":("app",),
          "windows":(),"screens":(),"wait":()}
TOKENS=re.compile(r"""[^\s{};'"]+|'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"|[{};]|\s+""")
def parse(source,validate=lambda *_:None):
    if not 0<len(source)<=32768:raise ValueError("Expected 1 to 32768 characters")
    words=[]
    i=0
    for token in TOKENS.finditer(source):
        if token.start()!=i:raise ValueError("Unclosed quotation")
        i=token.end()
        if not token[0].isspace() and token[0]!=";":words.append(token[0])
    if i!=len(source):raise ValueError("Invalid quotation")
    words.reverse()
    def take():
        if not words:raise ValueError("Incomplete instruction")
        return words.pop()
    def arg():
        word=take()
        if word in ("{","}"):raise ValueError("Expected an argument")
        return shlex.split(word)[0] if word[0] in "'\"" else word
    def number(low,high):
        n=int(arg())
        if not low<=n<=high:raise ValueError(f"Expected {low} through {high}")
        return n
    def area():
        return [number(0,32767),number(0,32767),number(1,2048),number(1,2048)]
    def condition():
        kind=take()
        reverse=kind=="not"
        if reverse:kind=take()
        if kind in ("window","active","changed","pane","app","overlay"):
            args=[arg()]
            if not args[0].strip():raise ValueError("Empty condition")
        elif kind=="pixel":
            args=[number(0,32767),number(0,32767),arg().removeprefix("#").lower(),number(0,255)]
            if not re.fullmatch("[0-9a-f]{6}",args[2]):raise ValueError("Expected RRGGBB")
        else:raise ValueError("Expected app, pane, overlay, window, active, changed or pixel")
        return kind,args,reverse
    def block(depth=0):
        if depth>8:raise ValueError("At most eight nested blocks")
        if depth and take()!="{":raise ValueError("Expected {")
        out=[]
        while words and words[-1]!="}":
            verb=take()
            if verb=="if":
                test=condition()
                yes=block(depth+1)
                no=[]
                if words and words[-1]=="else":
                    take()
                    no=block(depth+1)
                out.append((verb,test,yes,no))
            elif verb=="repeat":out.append((verb,number(1,50),block(depth+1)))
            elif verb in ("expect","infer","await"):
                label=arg() if verb=="infer" else number(1,30000) if verb=="await" else None
                out.append((verb,label,condition()))
            elif verb=="mark":out.append((verb,arg(),area()))
            elif verb in ("go","settings","save"):out.append((verb,arg()))
            elif verb in COMMANDS:
                opts={key:number(-50,50) if key=="clicks" else number(0,32767) if key in ("x","y","to_x","to_y") else arg() for key in COMMANDS[verb]}
                validate(verb,opts)
                out.append((verb,opts))
            else:raise ValueError("Unknown instruction "+verb)
        if depth:
            if take()!="}":raise ValueError("Expected }")
        elif words:raise ValueError("Unexpected }")
        return out
    result=block()
    if not result:raise ValueError("Empty program")
    return result

class Runner:
    def __init__(self,pilot,target,emit):
        self.pilot,self.target,self.emit=pilot,target,emit
        self.marks={}
        self.steps=self.calls=0
        self.end=time.monotonic()+120

    def call(self,op,**args):
        self.calls+=1
        if self.calls>1000 or time.monotonic()>=self.end:raise ValueError("Flow limit reached")
        if op in COMMANDS and op not in ("windows","screens"):args["look"]=False
        result=self.pilot.call(op,dict(args,target=self.target))[0]
        if op=="look":return base64.b64decode(result["data"])
        if op in ("windows","screens"):return json.loads(result["text"])

    def mark(self,area):
        from PIL import Image
        with Image.open(io.BytesIO(self.call("look",area=area))) as image:
            return zlib.crc32(image.tobytes())

    def test(self,condition):
        kind,args,reverse=condition
        if kind in ("window","active"):
            match=args[0].casefold()
            value=any((kind=="window" or w.get("active")) and
                any(match in str(w.get(field,"")).casefold() for field in ("title","app"))
                for w in self.call("windows")["windows"])
            ok=value
        elif kind in ("app","pane","overlay"):
            self.pilot.desk(self.target)
            folder=self.pilot.consent.folder if self.target=="live" else self.pilot.sandbox.run/"pacific-pilot"
            until=time.monotonic()+1.5
            while True:
                try:value=json.loads((folder/"navigation").read_text())[kind]
                except FileNotFoundError:
                    if time.monotonic()>=until:raise ValueError("Native navigation state unavailable")
                    time.sleep(.02)
                    self.pilot.desk(self.target)
                    continue
                except (OSError,KeyError,ValueError,TypeError):raise ValueError("Native navigation state unavailable")
                break
            ok=value.casefold()==args[0].casefold()
        elif kind=="changed":
            if args[0] not in self.marks:raise ValueError("Unknown mark "+args[0])
            area,before=self.marks[args[0]]
            ok=value=self.mark(area)!=before
        else:
            from PIL import Image
            x,y,color,tolerance=args
            with Image.open(io.BytesIO(self.call("look",area=[x,y,1,1]))) as shot:
                rgb=shot.convert("RGB").getpixel((0,0))
            value=bytes(rgb).hex()
            ok=max(abs(a-b) for a,b in zip(rgb,bytes.fromhex(color)))<=tolerance
        return ok!=reverse,dict(check=kind,arguments=args,negated=reverse,observed=value)

    def run(self,program):
        for op,*args in program:
            self.steps+=1
            if self.steps>500 or time.monotonic()>=self.end:raise ValueError("Flow limit reached")
            if op=="repeat":
                for _ in range(args[0]):self.run(args[1])
            elif op=="if":
                ok,_=self.test(args[0])
                self.run(args[1] if ok else args[2])
            elif op in ("expect","infer","await"):
                label,condition=args
                until=time.monotonic()+(label/1000 if op=="await" else 0)
                while True:
                    ok,evidence=self.test(condition)
                    if ok or time.monotonic()>=until:break
                    time.sleep(.04)
                if op=="infer":self.emit(dict(hypothesis=label,supported=ok,**evidence))
                elif not ok:raise ValueError(op+" failed "+json.dumps(evidence))
            elif op=="mark":
                if len(self.marks)>=16:raise ValueError("At most 16 marks")
                self.marks[args[0]]=(args[1],self.mark(args[1]))
            elif op=="save":
                picture=self.call("look")
                with os.fdopen(os.open(args[0],os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600),"wb") as f:f.write(picture)
            elif op in ("go","settings"):
                self.call("key",keys="super+space")
                self.call("type",text=":s "+args[0] if op=="settings" else args[0])
                self.call("key",keys="Return")
            elif op=="wait":self.call("wait",seconds=1)
            else:
                result=self.call(op,**args[0])
                if result is not None:self.emit(result)

def main(argv):
    parser=argparse.ArgumentParser(prog="pacific-native flow",description=__doc__,
        epilog='Example: pacific-native flow \'if active Pacific-Native { settings "Traffic Monitor" }\'')
    group=parser.add_mutually_exclusive_group()
    group.add_argument("--live",metavar="TASK",help="Request permission to operate your current session for this task")
    group.add_argument("--project",type=Path,help="Test a built Native source tree")
    parser.add_argument("--check",action="store_true",help="Parse without starting a session")
    parser.add_argument("program",help="Instructions or - for standard input")
    args=parser.parse_args(argv)
    sys.path.insert(0,"/usr/lib/pacific-shell")
    try:
        from pacificpilot.server import Pilot,Refused,check
        from pacificpilot.native import NativeSandbox
    except ImportError:
        parser.error("Install pacific-shell with Pacific Pilot to use flow")
    def emit(value):print(json.dumps(value,ensure_ascii=False),flush=True)
    try:
        program=parse(sys.stdin.read(32769) if args.program=="-" else args.program,check)
        if args.check:return 0
        agent=Pilot()
        try:
            with tempfile.TemporaryDirectory(prefix="pacific-flow-") as folder:
                if args.live is not None:
                    if not args.live.strip():raise ValueError("Describe the live task")
                    agent.call("request_access",dict(task=args.live,explanation="Run the requested Flow program using Pilot to read and operate this desktop."))
                    agent.live()
                else:
                    root=args.project or Path(__file__).resolve().parents[2]
                    if args.project is None and (root/"PacificNative").is_file():
                        # Older Pilot releases recognize a Native project by its Swift directory.
                        for name in ("start.py","broker.py","host","PacificNative","icons"):(Path(folder)/name).symlink_to(root/name)
                        (Path(folder)/"Swift").mkdir()
                        root=Path(folder)
                    agent.sandbox=NativeSandbox(root)
                runner=Runner(agent,"live" if args.live is not None else "test",emit)
                start=time.monotonic()
                runner.run(program)
                emit(dict(steps=runner.steps,operations=runner.calls,milliseconds=round((time.monotonic()-start)*1000)))
        finally:agent.close()
    except (Refused,RuntimeError,OSError,ImportError,ValueError) as e:
        parser.exit(1,f"Flow stopped. {e}\n")
    return 0
