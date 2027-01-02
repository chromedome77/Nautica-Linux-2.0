"""Run python3 -IB native/tests/terminal_graphs.py ROOT [RENDERER].
ROOT is the extracted package root containing usr/lib/pacific-native.
Exercise both weights through a disposable Wayland display and Terminal PTY.
"""
from contextlib import ExitStack
from io import BytesIO
from pathlib import Path
import os
import subprocess as sp
import sys
import tempfile
import time
from PIL import Image, ImageChops


def fixture(home):
    marker = r"\[\e[0;48;2;237;19;185m\] "
    prompt = ""
    for weight in (0, 1):
        style = fr"\[\e[0;{weight};38;2;255;255;255;48;2;0;0;0m\]"
        for first in range(0, 256, 32):
            prompt += marker + style + "".join(chr(0x2800+i) for i in range(first, first+32))
            prompt += r" W i █ \[\e[0m\]\n"
    return dict(HOME=str(home), LANG="C.UTF-8", PATH="/usr/bin", SHELL="/usr/bin/bash",
                TERM="xterm-256color", PS1=prompt+marker+r"\[\e[0m\]\n$ ")


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=3)
        except sp.TimeoutExpired:
            child.kill()
            child.wait()


def capture(package, binary):
    with tempfile.TemporaryDirectory() as d, ExitStack() as stack:
        root = Path(d)
        os.environ.clear()
        os.environ.update(PATH="/usr/bin", LANG="C.UTF-8", HOME=d, XDG_RUNTIME_DIR=d,
                          XDG_SESSION_TYPE="wayland", XDG_CONFIG_HOME=d, XDG_CACHE_HOME=d,
                          XDG_DATA_HOME=d, PACIFIC_TEST="1", LIBGL_ALWAYS_SOFTWARE="1",
                          DBUS_SESSION_BUS_ADDRESS="unix:path="+d+"/no-bus",
                          DBUS_SYSTEM_BUS_ADDRESS="unix:path="+d+"/no-system")
        sys.path.insert(0, str(package))
        import naut
        from host.core.isolation import native_command
        from host.apps import terminal_service

        def launch(args, **kwargs):
            proc = sp.Popen(args, cwd=root, stdin=sp.DEVNULL, **kwargs)
            stack.callback(stop, proc)
            return proc

        server = package/"windowserver/labwc"
        seat = launch([server, "-C", package/"labwc"], env=dict(
            os.environ, WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1", WLR_RENDERER="pixman",
            WLR_XWAYLAND="/usr/bin/false", LABWC_UPDATE_ACTIVATION_ENV="0"))
        for _ in range(100):
            if (root/"wayland-0").is_socket():
                break
            assert seat.poll() is None
            time.sleep(.05)
        else:
            raise RuntimeError("Private compositor did not start")
        sys.path.insert(0,str(Path(__file__).resolve().parent))
        from private_input import connect
        connect(stack,d,seat)
        terminal_service.account_env = fixture
        command = native_command(package, True, models=[], server=server)
        at = command.index("--")
        command[at:at] = ["--setenv", "PACIFIC_OPEN_TERMINAL", "1",
                          "--ro-bind", str(binary), "/opt/pacific-native/PacificNative"]
        stack.enter_context(terminal_service.channel(command))
        fds = [int(command[i+1]) for i, a in enumerate(command) if a in ("--ro-bind-fd", "--ro-bind-data")]
        try:
            desk = launch(command, pass_fds=fds)
        finally:
            for fd in fds:
                os.close(fd)
        # At the default 13 px font, 17 magenta cells mark the grid origin
        # and the end of PTY output independently of window placement.
        for _ in range(60):
            time.sleep(.2)
            assert desk.poll() is None
            raw = sp.check_output(["grim", "-"], timeout=5)
            frame = Image.open(BytesIO(raw)).convert("RGB")
            delta = ImageChops.difference(frame, Image.new("RGB", frame.size, (237, 19, 185)))
            box = delta.convert("L").point(lambda v: 255 if v == 0 else 0).getbbox()
            if box and box[2]-box[0] == 8 and box[3]-box[1] == 17*16:
                return frame.crop((box[2], box[1], box[2]+39*8, box[1]+16*16)).convert("L")
        raise RuntimeError("Terminal fixture did not appear")


def check(grid):
    def cell(col, row):
        return grid.crop((8*col, 16*row, 8*col+8, 16*row+16))

    # Unicode numbers dots 1–3 down the left, 4–6 down the right, then 7 and 8.
    for weight, start in (("regular", 0), ("bold", 8)):
        for row in range(start, start+8):
            assert all(cell(c, row).getbbox() is None for c in (32, 34, 36, 38)), "ink in space"
            assert all(cell(c, row).getbbox() for c in (33, 35)), "missing text"
            assert cell(37, row).getbbox() == (0, 0, 8, 16), "full block no longer fills cell"
        for mask in range(256):
            glyph = cell(mask % 32, start+mask//32)
            if mask == 0:
                assert glyph.getbbox() is None, f"{weight} U+2800 should be blank"
            bits = 0
            for i, bit in enumerate((1, 8, 2, 16, 4, 32, 64, 128)):
                x, y = (i % 2)*4, (i//2)*4
                if glyph.crop((x, y, x+4, y+4)).getextrema()[1] >= 96:
                    bits |= bit
            assert bits == mask, f"{weight} U+{0x2800+mask:04X} rendered as U+{0x2800+bits:04X}"
    assert cell(33, 0).tobytes() != cell(33, 8).tobytes(), "lost bold weight"


if __name__ == "__main__":
    package = Path(sys.argv[1]).resolve()/"usr/lib/pacific-native"
    binary = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else package/"PacificNative"
    check(capture(package, binary))
    print("Passed all 256 Braille patterns in regular and bold, spacing and full blocks")
