"""python3 -IB native/tests/file_search_response.py Desktop Native/native evidence"""
import json, os, re, statistics, sys, tempfile, time
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from pacificpilot.native import NativeSandbox

native, out = (Path(a).resolve() for a in sys.argv[2:4])
out.mkdir(parents=True, exist_ok=True)
build = native.parent/"Packages/native-build"
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    for name in ("Swift", "broker.py", "naut.py", "host"):
        (path/name).symlink_to(native/name)
    for name in ("icons", "PacificNative"):
        (path/name).symlink_to(build/name)
    (path/"start.py").symlink_to(native/"tests/profile.py")
    with NativeSandbox(path, width=1280, height=840, dark=False, settings=dict(
            reduceMotion=1, logoStill=1, aiNoWeekly=1, do_not_disturb=1)) as desk:
        def logs():
            return (desk.folder/"desktop.log").read_text(errors="replace")
        def samples():
            return [float(t) for t in re.findall(r"^input to submit ([0-9.]+)$", logs(), re.M)]
        def key(name):
            desk("key", keys=name)
        def measure(name):
            before = len(samples())
            key(name)
            end = time.monotonic() + 4
            while len(samples()) == before and time.monotonic() < end:
                time.sleep(.02)
            values = samples()[before:]
            assert len(values) == 1, (name, values, logs()[-500:])
            return values[0]
        def shot(name):
            desk("look", path=str(out/(name+".png")), cursor=False)
        root = desk.home/".local/share/pacific-native/Documents"
        for i in range(15):
            folder = root/f"Project {i}"
            folder.mkdir()
            for j in range(800):
                file = folder/f"Report {(i*800+j)*7919 % 12000:05d}.txt"
                file.touch()
                os.utime(file, (1700000000, 1700000000+i*800+j))
        desk.app("finder")
        key("super+r")
        time.sleep(1)
        data = {}
        for group in ("finder", "spotlight"):
            if group == "spotlight":
                key("Escape")
                key("super+space")
                key("super+2")
            data[group+"_first"] = [measure("z")]
            shot(group+"_miss")
            key("BackSpace")
            data[group+"_miss"] = [measure(k) for k in "zqxzqxzqxzqx"]
            key("Escape")
            if group == "spotlight":
                key("super+space")
                key("super+2")
            data[group+"_broad"] = [measure(k) for k in ["r", "BackSpace"]*6][::2]
            key("r")
            shot(group+"_broad")
            print(group, data, flush=True)
        assert "Traceback" not in logs() and "Pacific-Native is running." in desk.logs()
        summary = {k: [min(a), statistics.median(a), max(a)] for k, a in data.items()}
        print("min, median, max in ms", summary)
        (out/"results.json").write_text(json.dumps(dict(samples=data,summary=summary), indent=2))
