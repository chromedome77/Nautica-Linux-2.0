"""python3 -IB native/tests/power_menu.py Desktop Native/native evidence

Restart, Shut Down and Sleep in the system menu of a test desktop, where power_service only pretends."""
from pathlib import Path
import sys
import time
from PIL import Image

sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox

out = Path(sys.argv[3]).resolve()
out.mkdir(parents=True, exist_ok=True)
with NativeSandbox(Path(sys.argv[2]).resolve(), width=1280, height=840, dark=False, settings=dict(logoStill=1, aiNoWeekly=1, do_not_disturb=1)) as desk:
    assert desk.env["PACIFIC_TEST"] == "1"
    channel = max(Path("/tmp").glob("pacific-ending-*"), key=lambda p: p.stat().st_mtime)
    def status(): return (channel/"status").read_text().rstrip("\n").split("\t")
    def shot(name):
        path = out/f"power-{name}.png"
        desk("look", path=str(path), cursor=False)
        with Image.open(path) as image:
            return image.convert("L")
    def black(): return shot("black").getextrema()[1] == 0
    def until(what, seconds):
        end = time.monotonic()+seconds
        while not what():
            assert time.monotonic() < end, status()
            time.sleep(.3)
    def choose(row):
        desk("click", x=27, y=15)
        desk("wait")
        shot("menu")
        desk("click", x=80, y={"restart": 243, "shutdown": 265}[row])
        desk("wait")

    assert status()[1:4] == ["yes"]*3, status()
    choose("restart")
    shot("question")
    desk("key", keys="Escape")
    desk("wait")
    time.sleep(2)
    assert status()[4] == "" and not black(), "Cancel must not send anything"
    for number, row in enumerate(("restart", "shutdown"), 1):
        choose(row)
        shot(row)
        desk("key", keys="Return")
        until(lambda: status()[4] == f"{row} {number} done", 6)
        until(black, 4)
        # As if the system had refused after all: the desktop comes back.
        (channel/"next").write_text(f"power\tyes\tyes\tyes\t{row} {number} failed\n")
        (channel/"next").replace(channel/"status")
        until(lambda: not black(), 4)
        shot(row+"-refused")
        desk("key", keys="Escape")
        desk("wait")
    assert "Pacific-Native is running." in desk.logs()
    print("Restart and Shut Down: question, Cancel, black screen and refusal passed.")
