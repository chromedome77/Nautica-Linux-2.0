"""Run with the Native project and a directory containing Roller.app and Pacific Installer.app."""
from pathlib import Path
import os
import signal
import time
import subprocess
import sys
import zipfile

root = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(root), str(root/"sdk/PacificApp/Testing")]
from controls import Controls
from pacificpilot.native import NativeSandbox
from pacificpilot.sandbox import Sandbox


def refused(ui, control):
    try:
        ui.press(control)
    except (ValueError, TimeoutError):
        return
    raise AssertionError("Activated a stale or unavailable control")


def native_test(desk):
    docs = desk.home/".local/share/pacific-native/Documents"
    name = "Ócean 🐚.txt"
    (docs/name).write_text("private document contents")
    desk.app("finder")
    ui = Controls(desk, "Nautica OS Native")
    forward = ui.find("Forward", enabled=False)
    refused(ui, forward)
    ui.press(ui.find("List", actionable=True))
    ui.find("List", checked=True)
    ui.press(ui.find("Documents", "list item"))
    ui.find("Documents", "list item", selected=True)
    # Two consecutive semantic selections must not become a pointer double-click.
    for _ in range(2):
        ui.press(ui.find("Documents", "list item"))
    ui.find("Documents", "list item", selected=True)
    desk("key", keys="super+shift+o")
    desk("key", keys="super+r")
    ui.press(ui.find(name, "list item"))
    ui.find(name, "list item", selected=True)
    ui.find("Share", enabled=True, actionable=False)
    assert all("private document contents" not in c.name for c in ui.read())
    previous = ui.find("Icons")
    old = previous.node.get_action_iface()
    desk("key", keys="super+shift+n")
    desk("type", text="privatetest")
    modal = ui.read()
    assert modal and not any(c.actionable or "privatetest" in c.name or c.name==name for c in modal),modal
    refused(ui, previous)
    try:
        assert not old.do_action(0)
    except ui.glib.Error:
        pass  # A defunct AT-SPI object may already have been unregistered.
    desk("key", keys="Escape")
    ui.find("List", checked=True)
    refused(ui, previous)
    assert not (docs/"privatetest").exists()
    desk("key", keys="F7")
    for _ in range(25):
        if ui.find("Icons").focused:
            break
        desk("key", keys="Tab")
    else:
        raise AssertionError("Finder Icons did not receive focus")
    desk("key", keys="space")
    ui.find("Icons", checked=True, focused=True)
    desk("key", keys="Escape")
    print("Finder selection, modal privacy, stale references and keyboard parity passed.", flush=True)
    desk.app("calculator")
    for key, expected in [("7","7"), ("Multiply","7×"), ("6","7×6"), ("Equals","42")]:
        ui.press(ui.find(key))
        ui.find("Result "+expected, "label", actionable=False)
    # Acknowledging a key before publishing its result used to lose the following key.
    for _ in range(3):
        for key in ("All Clear","7","Multiply","6","Equals"):
            ui.press(ui.find(key))
        ui.find("Result 42","label")
    desk.app("textedit")
    desk("type", text="unsavedtext")
    ui.press(ui.find("Find", checked=False))
    ui.find("Find", checked=True, actionable=False)
    assert not any("unsavedtext" in c.name or c.node.get_text_iface() for c in ui.read())
    print("Calculator arithmetic and TextEdit Find passed.", flush=True)


def stop_test_worker(roller, worker, fixture):
    # Only the test subprocess's own timeout -> worker chain. Pin the task before checking its identity.
    def children(pid):
        for path in Path(f"/proc/{pid}/task").glob("*/children"):
            try:
                yield from map(int, path.read_text().split())
            except ProcessLookupError:
                pass
            except FileNotFoundError:
                pass

    deadline = time.monotonic()+4
    while roller.poll() is None and time.monotonic()<deadline:
        for parent in children(roller.pid):
            for pid in children(parent):
                try:
                    fd = os.pidfd_open(pid)
                except ProcessLookupError:
                    continue
                try:
                    proc = Path(f"/proc/{pid}")
                    if not (proc/"exe").samefile(worker):
                        continue
                    if (proc/"cmdline").read_bytes().split(b"\0")[1:] != [b"test",os.fsencode(fixture),b""]:
                        continue
                    signal.pidfd_send_signal(fd, signal.SIGKILL)
                    return
                except (FileNotFoundError, ProcessLookupError):
                    pass
                finally:
                    os.close(fd)
        time.sleep(.002)
    raise AssertionError("No matching archive worker remained in the test process")


def application_test(desk, apps):
    path = desk.home/"Seasons.zip"
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as fixture:
        fixture.writestr("Winter.txt", "Snow")
        # Keep the actual test operation running long enough to target just this worker.
        with fixture.open("Spring.txt", "w") as member:
            block = b"Rain"*(1<<18)
            for _ in range(128):
                member.write(block)
    contents = apps/"Roller.app/Contents"
    roller = subprocess.Popen([contents/"MacOS/Roller",path], env=desk.env, stdout=desk.log, stderr=desk.log)
    try:
        ui = Controls(desk, "local.nautica.Roller")
        row = ui.find("Select Winter.txt", actionable=True, stable=True)
        ui.press(row)
        ui.find("Extract Selected…")
        refused(ui, row)
        test = ui.find("Test", enabled=True, stable=True)
        assert test.node.get_description()=="Read every entry without extracting files"
        ui.press(test)
        stop_test_worker(roller, contents/"Helpers/worker", path)
        ui.find("The worker stopped unexpectedly. Check the result before retrying.", "status bar")
        assert roller.poll() is None
        ui.find("Deselect Winter.txt")
        ui.press(ui.find("Test", enabled=True, stable=True))
        result = ui.find("All entries could be read.", "status bar", actionable=False)
        assert min(result.bounds[2:])>0
        ui.press(ui.find("Clear 1 selected", enabled=True, stable=True))
        ui.find("Extract All…")
        desk("key", keys="super+q")
        assert roller.wait(timeout=6)==0
        print("Roller survived actual worker termination, retained the selection and tested the archive again.",flush=True)
    finally:
        if roller.poll() is None:
            roller.terminate()
            roller.wait(timeout=6)
    desk("launch", command=[str(apps/"Pacific Installer.app/Contents/MacOS/Pacific Installer")])
    installer = Controls(desk, "local.nautica.Installer")
    open_package = installer.find("Open Package…", actionable=True)
    assert open_package.node.get_description()=="Inspect a package before installing it"
    installer.find("Only standalone desktop apps can be imported.", "status bar", actionable=False)
    desk("key", keys="super+q")
    print("Installed Roller selection, archive test and Installer controls passed.", flush=True)


if __name__ == "__main__":
    native, apps = (Path(p).resolve() for p in sys.argv[1:3])
    if len(sys.argv)==3:
        for mode in ("Standard","GrayAcrylic","apps"):
            subprocess.run([sys.executable,"-IB",__file__,native,apps,mode],check=True,timeout=110)
    elif sys.argv[3]=="apps":
        with Sandbox(root,width=1260,height=835,software=True) as desk:
            application_test(desk,apps)
    else:
        theme = sys.argv[3]
        scale = 1 if theme=="Standard" else 2
        with NativeSandbox(native,width=1260*scale,height=835*scale,scale=scale,dark=scale==1,
                           settings={"reduceMotion":1,"aiNoWeekly":1,"titleBarTheme":theme},
                           extra={"PACIFIC_TEST_ATSPI":"actions"}) as desk:
            native_test(desk)
