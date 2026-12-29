"""Test a private, disposable account with two launches. No real lock requests."""
from pathlib import Path
import json
import plistlib
import shutil
import subprocess
import sys
import time
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

source=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(mode=0o700,exist_ok=True,parents=True)
picture=source.parent/'assets/LumenOS-Wallpaper-Light.png'
if not picture.exists():picture=source/'LumenOS-Wallpaper-Light.png'
saved={}
start=subprocess.Popen

def prepare(command,**options):
    if command[0]=='dbus-run-session':
        home=Path(options['env']['HOME'])/'.local/share/pacific-native'
        (home/'Preferences').mkdir(exist_ok=True)
        (home/'Pictures').mkdir(exist_ok=True)
        for key,data in saved.items():
            target=home/key
            target.write_bytes(data)
            target.chmod(0o600)
        shutil.copyfile(picture,home/'Pictures/Blossom.png')
        (home/'Pictures/Broken.png').write_bytes(b'invalid')
    return start(command,**options)

def check(d,restore):
    home=d.home/'.local/share/pacific-native'
    power='Preferences/org.pacific.power.plist'
    def shot(name):
        d('move',x=1210,y=400)
        time.sleep(.5)
        d('look',path=str(out/(name+'.png')),cursor=False)
    def click(x,y):
        d('click',x=x,y=y)
        time.sleep(.35)
    def control(label):
        for _ in range(60):
            for node in json.loads((home/'.test-controls').read_bytes())['nodes']:
                if node['label']==label:
                    b=node['bounds']
                    click(b['x']+b['w']//2,b['y']+b['h']//2)
                    return
            time.sleep(.05)
        raise AssertionError(label)
    def expect(code):
        actual=None
        for _ in range(80):
            if (home/power).is_file():
                actual=plistlib.loads((home/power).read_bytes())['values'].get('lockLook')
                if actual==code:return
            time.sleep(.08)
        raise AssertionError((actual,code))
    d.app('settings')
    time.sleep(.75)
    d('key',keys='super+f')
    d('type',text='Lock screen background')
    d('key',keys='Return')
    time.sleep(.8)
    if not restore:
        control('Dusk')
        control('Clock size Large')
        control('Time format 24h')
        expect('222')
        control('Choose Image…')
        click(500,289)
        click(930,669)
        expect('322')
        shot('personal')
        assert (home/'.art-lock').stat().st_size==8424000
        assert (home/'.art-lock').stat().st_mode & 0o777==0o600
        for path in (power,'.art-lock'):saved[path]=(home/path).read_bytes()
    else:
        shot('restored')
        control('Lagoon')
        expect('122')
        control('My Picture')
        expect('322')
        control('Replace Image…')
        click(500,319)
        click(930,669)
        time.sleep(1.4)
        shot('rejected')
        d('key',keys='Escape')
        assert (home/'.art-lock').read_bytes()==saved['.art-lock']
        control('Remove…')
        click(698,518)
        expect('022')
        assert not (home/'.art-lock').exists()
        shot('removed')
    assert (home/'Pictures/Blossom.png').read_bytes()==picture.read_bytes()
    assert 'Traceback' not in d.logs()

with patch.object(subprocess,'Popen',prepare):
    for restore in (False,True):
        with NativeSandbox(source,width=1280,height=860,dark=not restore,samples=False,
                           settings=dict(aiNoWeekly=1,logoStill=1,dock_hide=1),
                           extra={'PACIFIC_TEST_CONTROLS':'1'}) as desk:
            check(desk,restore)
print('Private image, clock, restart, malformed replacement and removal passed.')
