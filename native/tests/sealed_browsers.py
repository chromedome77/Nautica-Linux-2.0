"""Real browsers in walls, with their windows on Native's own desktop. Needs the network for one page, and shows nothing.
python3 -IB tests/sealed_browsers.py Desktop extracted/usr/lib/pacific-native evidence [chromium|firefox]
"""
from contextlib import ExitStack
import json, os, subprocess as sp, sys, tempfile, time
from pathlib import Path
from unittest.mock import patch

sys.path[:0] = [sys.argv[1], sys.argv[2]]
from pacificpilot.sandbox import Hands
import naut
from host.apps import app_service, spaces
from host.core.isolation import stop
from host.desktop import session

out = Path(sys.argv[3]).resolve()
out.mkdir(parents=True, exist_ok=True)


def wait(ready, what, timeout=25):
    until = time.monotonic()+timeout
    while not ready():
        assert time.monotonic() < until, what
        time.sleep(.1)


def program(pid):
    try:
        return Path(f"/proc/{pid}/comm").read_text()
    except OSError:
        return ""


def links(pid):
    """The network interfaces that this process has."""
    return {line.split(":")[0].strip() for line in Path(f"/proc/{pid}/net/dev").read_text().splitlines()[2:]}


def below(pid):
    found = [pid]
    for p in found:
        for task in Path(f"/proc/{p}/task").glob("*/children"):
            found += map(int, task.read_text().split())
    return found


def check(stack, seat, browser):
    home = seat/"home"
    for name in ("Desktop", "Downloads", "Documents", "Pictures", "Videos", "Music"):
        (home/name).mkdir(parents=True)
    data = home/".local/share/pacific-native"
    data.mkdir(parents=True, mode=0o700)
    (data/"Preferences.txt").write_text("reduceMotion\t1\naiNoWeekly\t1\n")
    log = stack.enter_context((out/(browser+".log")).open("wb"))
    env = dict(HOME=str(home), PATH="/usr/bin", LANG="C.UTF-8", XDG_RUNTIME_DIR=str(seat), XDG_CONFIG_HOME=str(home/".config"),
               XDG_DATA_HOME=str(home/".local/share"), XDG_CACHE_HOME=str(home/".cache"), XDG_DATA_DIRS=session.FRAME_DATA, WLR_BACKENDS="headless",
               WLR_RENDERER="pixman", WLR_XWAYLAND="/usr/bin/false", PACIFIC_NATIVE_SEAT="1", PACIFIC_TEST="1", PACIFIC_PANES=str(session.panes(seat)),
               PACIFIC_PILOT_CACHE=str(Path.home()/".cache/pacific-pilot"), DBUS_SESSION_BUS_ADDRESS=f"unix:path={seat}/no-session",
               DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={seat}/no-system")

    def launch(*args):
        child = sp.Popen(args, env=env, cwd=home, stderr=log, stdout=log)
        stack.callback(stop, child)
        return child
    server = launch(session.window_server(home, seat), "-C", session.seat_settings(seat))
    wait((seat/"wayland-0").is_socket, "no window server")
    # The session gets this from the server's own start command. See sealed_init.
    env.update(WAYLAND_DISPLAY="wayland-0", PACIFIC_SEALED="wayland-0", LABWC_PID=str(server.pid), XDG_CURRENT_DESKTOP="PacificNative", XDG_SESSION_TYPE="wayland")
    sp.run(["wlr-randr", "--output", "HEADLESS-1", "--custom-mode", "1440x900"], env=env, check=True, timeout=5)
    desk = Hands(env, log)
    stack.callback(desk.close)
    shell = launch(sys.executable, "-IB", session.HERE/"start.py", "window", "--software")
    desk("wait", window="Pacific-Native", seconds=15)
    desk("wait", seconds=1)
    stack.enter_context(patch.dict(os.environ, {**env, "XDG_DATA_DIRS": "/usr/share"}))
    del os.environ["PACIFIC_TEST"]      # it refuses to start apps. This service only has the temporary home.
    stack.enter_context(patch.object(spaces, "rooms", return_value=home/"spaces"))
    service = app_service.Controller()
    stack.callback(service.close)
    service.look()
    app = next(a for a in service.shared.values() if a.launcher == browser)

    def windows():
        return [w for w in desk("windows")["windows"] if w["app"] == browser]
    for mode, title in (("network", "Example Domain"), ("isolated", None)):
        stamp = service.spec(app.key, app)[1]
        if mode == "isolated":
            assert service.handle(f"access {app.key}\t{stamp}\tisolated".encode(), lambda: False).startswith("changed")
        assert service.mode(app.key, stamp) == mode
        reply = service.handle(("open "+app.key).encode(), lambda: False)
        assert reply.startswith("started"), reply.splitlines()[0]
        child, folder = service.children[app.key]
        run = Path(folder.name)
        plan = json.loads((run/"plan.json").read_text())
        assert plan["network"] == (mode == "network") and plan["window"][0] == browser
        wait(windows, "no window on the desktop under the launcher's name")
        assert not [w for w in desk("windows")["windows"] if w["app"] == "labwc" and w["title"] != "Pacific-Native"], "a boxed window"
        time.sleep(4)
        desk("key", keys="Escape")
        desk("key", keys="ctrl+t")
        desk("wait", seconds=2, quiet=.3)
        desk("key", keys="ctrl+l")
        desk("type", text="https://example.org/" if title else "https://example.net/")
        desk("key", keys="Return")
        if title:
            wait(lambda: any(w["title"].startswith(title) for w in windows()), "the page did not load")
        else:
            # Quitting saved the last session, so a tab of it may be back with its title. The kernel says what the browser can reach.
            time.sleep(4)
            inside = [p for p in below(child.pid) if program(p).startswith(browser)]
            assert inside and all(links(p) == {"lo"} for p in inside), [(p, program(p), links(p)) for p in inside]
            assert not [w for w in windows() if w.get("active") and w["title"].startswith("Example Domain")], "a new page loaded while isolated"
        desk("look", path=str(out/f"{browser}-{mode}.png"), cursor=False)
        before = len(windows())
        desk("key", keys="ctrl+n")
        wait(lambda: len(windows()) == before+1, "a second window belongs on the desktop too")
        time.sleep(1)
        desk("look", path=str(out/f"{browser}-{mode}-two.png"), cursor=False)
        child.terminate()
        wait(lambda: child.poll() is not None, "it does not quit", 10)
        wait(lambda: not windows(), "windows are left", 5)
        assert server.poll() is None and shell.poll() is None
        service.close() if mode == "isolated" else service.look()
        print(browser, mode, "passed, exit", child.returncode, flush=True)
        if mode == "network":
            service.children.pop(app.key, None)


for one in sys.argv[4:] or ("chromium", "firefox"):
    with ExitStack() as opened:
        check(opened, Path(opened.enter_context(tempfile.TemporaryDirectory())), one)
