"""Run with python3 -IB native/tests/drag_preview.py ROOT [RENDERER] on a GPU host.
ROOT is the extracted package root containing usr/lib/pacific-native. Only a new
headless compositor receives virtual input. No desktop images are saved.
"""
from contextlib import ExitStack
from io import BytesIO
from pathlib import Path
from PIL import Image, ImageChops, ImageStat
import os
import re
import statistics
import subprocess as sp
import sys
import tempfile
import time

package = Path(sys.argv[1]).resolve() / "usr/lib/pacific-native"
binary = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else package/"PacificNative"
sys.path.insert(0, str(package))
sys.path.insert(0,str(Path(__file__).resolve().parent))
from private_input import connect

width, height = 3840, 2160


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=3)
        except sp.TimeoutExpired:
            child.kill()
            child.wait()


def trial(mode, *, exercise=None, extra_settings=""):
    with tempfile.TemporaryDirectory() as d, ExitStack() as stack:
        root = Path(d)
        os.environ.clear()
        os.environ.update(PATH="/usr/bin", LANG="C.UTF-8", HOME=d, XDG_RUNTIME_DIR=d,
                          XDG_CONFIG_HOME=d, XDG_CACHE_HOME=d+"/cache", XDG_DATA_HOME=d+"/data",
                          DBUS_SESSION_BUS_ADDRESS="unix:path="+d+"/no-bus",
                          DBUS_SYSTEM_BUS_ADDRESS="unix:path="+d+"/no-system",
                          WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="gles2",
                          WLR_RENDER_DRM_DEVICE=str(next(Path("/dev/dri").glob("renderD*"))),
                          WLR_XWAYLAND="/usr/bin/false", LABWC_UPDATE_ACTIVATION_ENV="0",
                          XDG_SESSION_TYPE="wayland", PACIFIC_TEST="1")
        import naut
        from host.core.isolation import native_command
        log = root/"timings"
        stream = stack.enter_context(log.open("wb"))

        def launch(args, **kw):
            child = sp.Popen(args, cwd=root, stdin=sp.DEVNULL, stdout=stream, stderr=stream, **kw)
            stack.callback(stop, child)
            return child

        server = launch([package/"windowserver/labwc", "-C", package/"labwc"])
        for _ in range(200):
            if server.poll() is not None:
                raise RuntimeError(log.read_text(errors="replace")[-1500:])
            if (root/"wayland-0").is_socket():
                break
            time.sleep(.025)
        send,key=connect(stack,d,server)
        sp.run(["wlr-randr","--output","HEADLESS-1","--custom-mode","3840x2160@60Hz",
                "--scale","1"], check=True, timeout=5)
        data = root/".local/share/pacific-native"
        data.mkdir(mode=0o700, parents=True)
        settings = "loginApps\tsettings\nreduceMotion\t1\nlogoStill\t1\nstage\t0\n"
        if mode != "default":
            settings += "tintedDrag\t1\n"
        if mode in ("blue","opaque"):
            settings += "accent\tblue\n"
        if mode == "slate":
            settings += "accent\tslate\n"
        if mode in ("opaque","slate"):
            settings += "reduceTransparency\t1\n"
        (data/"Preferences.txt").write_text(settings+extra_settings)
        command = native_command(package, False, models=[], server=package/"windowserver/labwc")
        at = command.index("--")
        command[at:at] = ["--setenv","PACIFIC_PROFILE","1","--ro-bind",
                          str(binary),"/opt/pacific-native/PacificNative"]
        if exercise:
            command[at:at] = ["--setenv","PACIFIC_TEST_CONTROLS","1"]
        fds = [int(command[i+1]) for i,a in enumerate(command) if a in ("--ro-bind-fd","--ro-bind-data")]
        try:
            shell = launch(command, pass_fds=fds)
        finally:
            for fd in fds:
                os.close(fd)
        for _ in range(200):
            if b"first frame " in log.read_bytes():
                break
            if shell.poll() is not None:
                raise RuntimeError(log.read_text(errors="replace")[-1500:])
            time.sleep(.05)
        else:
            raise RuntimeError("No first frame: "+log.read_text(errors="replace")[-1500:])
        time.sleep(.8)

        def shot():
            raw = sp.check_output(["grim","-"], timeout=6)
            image = Image.open(BytesIO(raw)).convert("RGB")
            assert image.size == (width,height)
            return image

        def point(op,*items):
            send(4,op,int(time.monotonic()*1000)&0xffffffff,*items)
            send(4,4)

        def move(x,y):
            point(1,x,y,width,height)

        # The first enter can arrive at the seat's default coordinates.
        move(1000,540)
        time.sleep(.15)
        move(2210,790)
        time.sleep(.25)
        if exercise:
            exercise(data,key,point,move)
            assert shell.poll() is None and b"Traceback" not in log.read_bytes()
            return
        before = shot()
        # Use the solid content area of the General pane for comparison.
        area = (1830,820,2330,1380)
        original = before.crop(area)
        if mode == "blue":
            point(2,272,1)
            time.sleep(.15)
            move(1610,790)
            time.sleep(.35)
            try:
                held = shot().crop((1230,820,1730,1380))
                assert max(ImageStat.Stat(ImageChops.difference(held, original)).mean)>12, "missing preview"
                key(1)  # Escape must reach Settings before button release
            finally:
                point(2,272,0)
            time.sleep(.45)
            restored = shot().crop(area)
            assert max(ImageStat.Stat(ImageChops.difference(restored, original)).mean)<4, "Escape lost placement"
            print("Escape restored the original window. Checking the next two drags.", flush=True)
        for direction in (1,-1):
            start = 2210 if direction == 1 else 1610
            move(start,790)
            time.sleep(.12)
            point(2,272,1)
            time.sleep(.15)
            begin = time.monotonic()
            for j in range(1,121):
                time.sleep(max(0,begin+j/120-time.monotonic()))
                move(start-direction*j*5,790)
            time.sleep(.35)
            held = shot()
            point(2,272,0)
            time.sleep(.45)
            after = shot()
            dx = -600 if direction == 1 else 0
            dest = tuple(v+dx if i%2==0 else v for i,v in enumerate(area))
            def difference(frame):
                return max(ImageStat.Stat(ImageChops.difference(frame.crop(dest),original)).mean)
            assert difference(after)<4, (mode, "placement or restoration", difference(after))
            if mode=="default":
                assert difference(held)<4, "default drag lost content"
            else:
                assert difference(held)>12, "window visible under preview"
                if mode=="opaque":
                    assert held.getpixel((dest[0]+30,920))==(180,204,224)
                elif mode=="slate":
                    # Slate has separate light and dark grayscale swatches.
                    assert held.getpixel((dest[0]+30,920)) in ((211,)*3,(215,)*3)
                else:
                    assert max(ImageStat.Stat(held.crop(dest)).stddev)>5, "background missing"
        lines = log.read_text(errors="replace")
        moves = len(re.findall(r"^probe preview ",lines,re.M))
        samples = [float(row.split()[-1]) for row in lines.splitlines() if row.startswith("probe drag ")]
        assert len(samples)>5 and (moves>5 if mode!="default" else moves==0), (mode,moves)
        assert "Traceback" not in lines and shell.poll() is None
        intervals = [b-a for a,b in zip(samples,samples[1:]) if b-a<200]
        print(mode, len(samples), "motion frames,", moves, "position-only commits, median",
              round(statistics.median(intervals),2), "ms between submissions", flush=True)


if __name__=="__main__":
    for mode in ("default","blue","opaque","slate"):
        trial(mode)
