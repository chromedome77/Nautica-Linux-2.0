"""Exercise the installed login in a VM or on an isolated display with --private."""
import os, signal, subprocess, sys, time, tempfile
from pathlib import Path
from PIL import Image

if sys.argv[1:] == ["--private"] and os.getuid() != 0:
    with tempfile.TemporaryDirectory(prefix="nautica-login-") as directory:
        env = dict(PATH="/usr/bin",LANG="C.UTF-8",HOME=directory,XDG_RUNTIME_DIR=directory,
                   USER="tester", LOGNAME="tester", DBUS_SYSTEM_BUS_ADDRESS="unix:path="+directory+"/no-bus")
        result = subprocess.run([sys.executable, "-IB", Path(__file__).resolve(), "--headless"],
                                cwd=directory, env=env, stdin=subprocess.DEVNULL)
        sys.exit(result.returncode)
if sys.argv[1:] == ["--headless"]:
    assert os.getuid() != 0 and Path.cwd() == Path.home() == Path(os.environ["XDG_RUNTIME_DIR"])
    assert Path.cwd().parent == Path("/tmp") and Path.cwd().name.startswith("nautica-login-")
    assert not os.getenv("DISPLAY") and not os.getenv("WAYLAND_DISPLAY")
else:
    assert Path("/nautica-test-disk").exists() and os.geteuid()==1000
base = Path("/opt/nautica-linux-2.0")
runtime = Path(os.environ["XDG_RUNTIME_DIR"])
native = base/"usr/lib/pacific-native"
os.environ["HOME"]=str(Path.home()/".local/share/nautica-linux-2.0/home")
Path.home().mkdir(parents=True, exist_ok=True)
existing = set(Path("/dev/shm").glob("pacific-front-*"))


def check_windows(display):
    # Read the live session's own list, not a second test helper.
    title = "Nautica-window-%d" % os.getpid()
    def listed():
        for folder in set(Path("/dev/shm").glob("pacific-front-*")) - existing:
            if folder.is_symlink() or folder.stat().st_uid != os.getuid():
                continue
            try:
                rows = (folder/"windows").read_text().splitlines()
            except FileNotFoundError:
                continue
            if any(len(fields := row.split("\t")) >= 10 and fields[3] == title for row in rows):
                return folder/"windows"
        return None

    child = subprocess.Popen(["foot","--config=/dev/null","--title="+title,
                              "--app-id=foot","/usr/bin/sleep","120"], env=display)
    try:
        for _ in range(240):
            if child.poll() is not None:
                raise RuntimeError("The test terminal exited before reaching the Dock")
            if (windows := listed()):
                break
            time.sleep(.25)
        else:
            raise RuntimeError("The login helper never listed the test window")
    finally:
        if child.poll() is None:
            child.terminate()
        child.wait(timeout=15)
    for _ in range(80):
        if windows.is_file() and title not in windows.read_text():
            print("The login helper listed a real foot window and removed it on close.")
            return
        time.sleep(.25)
    raise RuntimeError("The login helper did not remove the closed window")


pid = os.fork()
if pid==0:
    os.setsid()
    sys.path.insert(0,str(native))
    import naut
    from host.desktop import session
    real = subprocess.Popen
    def simulated(argv, **kw):
        if "-S" in argv and Path(argv[0]).name == "labwc":
            kw["env"].update(WLR_BACKENDS="headless",WLR_RENDERER="pixman",WLR_HEADLESS_OUTPUTS="1")
            kw["stdout"]=kw["stderr"]=None
        return real(argv, **kw)
    subprocess.Popen = simulated
    sys.exit(session.login(False))
try:
    for _ in range(80 if sys.argv[1:] == ["--headless"] else 320):
        time.sleep(.25)
        if os.waitpid(pid, os.WNOHANG)[0]:
            sys.exit("Nautica login exited before drawing a frame.")
        sockets = [s for s in runtime.glob("pacific-seat-*/wayland-*") if s.is_socket()]
        if not sockets:
            continue
        frame = runtime/"frame.png"
        display = dict(os.environ,WAYLAND_DISPLAY=str(sockets[0]))
        if subprocess.run(["grim",frame],env=display,timeout=3).returncode:
            continue
        with Image.open(frame) as image:
            if len(set(image.convert("RGB").resize((120,75)).get_flattened_data()))>300:
                time.sleep(2)
                if os.waitpid(pid, os.WNOHANG)[0]:
                    sys.exit("Nautica exited just after startup.")
                print("Login rendered on a private", image.size, "Wayland seat.")
                check_windows(display)
                break
    else:
        sys.exit("No rendered Nautica login.")
finally:
    try:
        os.killpg(pid,signal.SIGTERM)
        os.waitpid(pid,0)
    except ProcessLookupError:
        pass
