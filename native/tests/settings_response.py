"""python3 -IB native/tests/settings_response.py ROOT [RENDERER] on the private 4K GPU seat."""
from io import BytesIO
from pathlib import Path
from PIL import Image
import statistics
import subprocess
import sys
import time

sys.path.insert(0,str(Path(__file__).resolve().parent))
from drag_preview import trial


def exercise(data,key,point,move):
    log=Path.home()/"timings"
    rows=(1043,1068,1093)  # General, Accessibility, Appearance

    def click(y,delay=.004):
        move(1690,y)
        time.sleep(delay)
        point(2,272,1)
        point(2,272,0)

    def selected(y):
        time.sleep(.12)
        strip=subprocess.check_output(["grim","-g","1710,1040 5x60","-"],timeout=5)
        with Image.open(BytesIO(strip)) as image:
            for row in rows:
                r,g,b=image.getpixel((2,row-1040))[:3]
                assert (b>r+100)==(row==y),(row,y,r,g,b)

    selected(rows[0])
    start=log.stat().st_size
    for y in rows[1:]*4:
        click(y)
        selected(y)
    lines=log.read_bytes()[start:].splitlines()
    times=[float(line.split()[-1]) for line in lines if line.startswith(b"input to submit ")]
    assert len(times)==8,times
    print("Quick sidebar clicks, median ms to submit",statistics.median(times))
    # Test the callback overlap directly instead of setting a machine-specific time limit.
    assert b"probe priority 1" in lines,lines
    start=log.stat().st_size
    click(rows[2],.05)
    selected(rows[2])
    assert b"probe priority" not in log.read_bytes()[start:]
    for y in (rows[1],rows[2],rows[0]):
        click(y,.001)
    selected(rows[0])
    click(rows[1],.05)
    selected(rows[1])


trial("blue",exercise=exercise,extra_settings="titleBarTheme\tGrayAcrylic\naiNoWeekly\t1\n")
