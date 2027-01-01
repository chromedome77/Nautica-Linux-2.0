"""Use a fresh home, no login configuration and a real interactive PTY."""
import os, pty, select, subprocess as sp, sys, tempfile, time, signal
from pathlib import Path
tools=Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    env=dict(PATH=str(tools)+":/usr/bin",HOME=tmp,LANG="C.UTF-8",TERM="xterm-256color",PACIFIC_TEST="1")
    def run(*args,ok=True):
        p=sp.run(args,cwd=root,env=env,text=True,capture_output=True,timeout=6)
        assert (p.returncode==0)==ok,(args,p.returncode,p.stderr,p.stdout)
        return p.stdout.strip()
    def shell(text,ok=True):return run("shoal","-c",text,ok=ok)
    def store(*args,ok=True):return run("shoal-store",*args,ok=ok)
    assert run("shoal","--version").startswith("Shoal 1.1.0")
    assert 'let colors' in run("shoal","--help")
    assert shell("let v = sun; begin; let v = rain snow; echo $v[2]; end; echo $v")=="snow\nsun"
    shell("let bad syntax",False)
    assert shell("echo hello | tr a-z A-Z; and echo ok")=="HELLO\nok"
    assert shell('take New Folder/Art; up 2; go new/ar; back; forward; pwd')==tmp+"/New Folder/Art"
    (root/"Next").mkdir()
    shell("go ne",False)
    assert shell("go New Folder; go; jump folder; pwd")==tmp+"/New Folder"
    assert shell("go New Folder; pwd")==tmp+"/New Folder"
    assert shell('go; pwd')==tmp
    assert shell('echo $__fish_config_dir')==tmp+"/.config/shoal"
    assert not (root/".config/fish").exists()
    store("save","folder","docs","","~/New Folder")
    assert shell('go @docs/Art; pwd; place @docs')==tmp+"/New Folder/Art\n"+tmp+"/New Folder"
    store("save","app","sayit","","/usr/bin/printf")
    assert shell("sayit '%s' 'two words'")=="two words"
    store("save","alias","msg","",'printf "%s!"')
    assert shell("msg 'hello world'")=="hello world!"
    for name,value in [("cd","ls"),("msg","date"),("runme","ls; echo unsafe"),("a b","ls"),("bad","echo $(pwd)"),("bad","echo TOKEN=sample")]:
        store("save","alias",name,"",value,ok=False)
    store("save","alias","msg","stale","ls",ok=False)
    store("save","alias","msg",'printf "%s!"',"printf '%s?'")
    assert shell("msg why")=="why?"
    store("remove","alias","msg","printf '%s?'")
    shell('type -q msg',False)
    store("save","alias","echo","","printf shadow")
    assert shell('echo hello')=="hello"
    store("remove","alias","echo","printf shadow")
    conf=root/".config/shoal/shortcuts.json"
    assert conf.stat().st_mode&0o777==0o600
    store("inject","LD_PRELOAD","ls",ok=False)
    store("save","alias","secrets","","printf API_KEY=sample",ok=False)
    assert store("location","docs")==tmp+"/New Folder"
    conf.chmod(0o644)
    store("list",ok=False)
    conf.chmod(0o600)
    # Terminal interaction exercises history, Tab, right-arrow, signal handling and private mode.
    (root/".bash_history").write_text("echo previous-bash-line\n")
    (root/"sunrise").mkdir()
    def interact(private=False):
        pid,fd=pty.fork()
        if not pid:
            os.chdir(root)
            os.execve(tools/"shoal",["shoal","-i"]+(["-P"] if private else []),env)
        seen=bytearray()
        def drain(duration):
            until=time.monotonic()+duration
            while time.monotonic()<until and select.select([fd],[],[],max(0,until-time.monotonic()))[0]:
                try:
                    block=os.read(fd,8192)
                    seen.extend(block)
                    if b"\x1b[6n" in block:os.write(fd,b"\x1b[1;1R")
                    if b"\x1b[0c" in block:os.write(fd,b"\x1b[?1;2c")
                except OSError:break
        try:
            drain(1)
            for cmd in ([b"echo private-line\r"] if private else [b"echo shoal-marker\r",b"echo shoal-m",b"\x1b[C\r",b"cd sun\t",b"\rpwd\r",b"sleep 4\r",b"\x03",b"echo continued\r",b"echo TEST_KEY=masked\r"]):
                os.write(fd,cmd);drain(.23)
            os.write(fd,b"exit\r");drain(.6)
            if not private:
                assert seen.count(b"shoal-marker")>=2 and b"/sunrise" in seen and b"continued" in seen,bytes(seen[-1700:])
        finally:
            os.close(fd)
            if os.waitpid(pid,os.WNOHANG)[0]==0:
                os.kill(pid,signal.SIGKILL);os.waitpid(pid,0)
    interact();interact(True)
    history=(root/".local/share/shoal/shoal_history").read_text()
    assert "shoal-marker" in history and not any(x in history for x in ("previous-bash-line","private-line","masked")),history
    conf.write_text("{")
    store("save","app","oops","","/usr/bin/ls",ok=False)
    assert conf.read_text()=="{"
print("Shell, PTY, history isolation, paths, aliases, conflicts and damaged settings passed.")
