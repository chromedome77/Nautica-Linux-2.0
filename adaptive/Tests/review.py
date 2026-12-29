"""Offline review path, with a disposable home and a fake Codex executable."""
from pathlib import Path
import json,os,shutil,subprocess,sys,tempfile
app=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as d:
    home=Path(d)
    tool=home/"pacific-adaptive-review"
    shutil.copy2(Path(sys.argv[1]) if len(sys.argv)>1 else app/"build"/tool.name,tool)
    bin=home/".local/bin"
    bin.mkdir(parents=True)
    leak=home/"leaks"
    leak.mkdir()
    kit=home/"Projects/NauticaOS"
    kit.mkdir(parents=True)
    (kit/"Desktop").symlink_to(app.parent,target_is_directory=True)
    swift=kit/"Native/native/Swift"
    swift.mkdir(parents=True)
    (swift/"Test.swift").write_text("let sample = 1")
    (home/"private.swift").write_text("PRIVATE_SAMPLE")
    (swift/"Escape.swift").symlink_to(home/"private.swift")
    (home/"pacific-adaptive-tell").write_text("#!/bin/sh\nexit 0\n")
    (home/"pacific-adaptive-tell").chmod(0o700)
    fake=bin/"codex"
    fake.write_text('''#!/usr/bin/python3 -I
import json,sys
from pathlib import Path
args=sys.argv
text=sys.stdin.read()
assert "PRIVATE_SAMPLE" not in text
assert "let sample = 1" in text
assert "read-only" in args and "shell_tool" in args and "--ephemeral" in args
assert json.loads(Path(args[args.index("--output-schema")+1]).read_text())["type"]=="object"
answer=dict(verdict="Example",next_step="Look again",findings=[dict(file="Test.swift",what="Sample issue",keeps="buffer",line=1,explains_the_growth=True,certainty="only possible",diff="sample diff")])
Path(args[args.index("--output-last-message")+1]).write_text(json.dumps(answer))
''')
    fake.chmod(0o700)
    def run(key,dry=True):
        env=dict(HOME=d,PATH="/usr/bin",CFFIXED_USER_HOME=d,PACIFIC_ADAPTIVE_HOME=d,PACIFIC_REVIEW="--show" if dry else "")
        return subprocess.run([tool,key],capture_output=True,env=env,text=True,timeout=30)
    def record(name,program):
        (leak/"test-22.json").write_text(json.dumps(dict(name=name,program=program,memory=8,kinds={},discard="PRIVATE_SAMPLE")))
    for bad in ("..","../test","t/x",".test","A"*81):
        assert run(bad).returncode!=0
    record("labwc","/usr/lib/pacific-compositor/labwc")
    result=run("test-22")
    print(result.stdout)
    assert result.returncode==0 and "," in result.stdout.split("]")[0] and "PRIVATE_SAMPLE" not in result.stdout
    record("PacificNative","/usr/lib/pacific-native/PacificNative")
    assert run("test-22",False).returncode==0
    assert "Sample issue" in (leak/"PacificNative.txt").read_text()
    assert (leak/"PacificNative.diff").read_text().strip()=="sample diff"
    fake.write_text("#!/bin/sh\nexit 1\n")
    assert run("test-22",False).returncode==0
    assert "couldn’t complete" in (leak/"PacificNative.txt").read_text() and not (leak/"PacificNative.diff").exists()
    assert not (leak/"PacificNative.txt").stat().st_mode & 0o077
    print("Review privacy, compositor, source bounds, report and failure recovery passed")
