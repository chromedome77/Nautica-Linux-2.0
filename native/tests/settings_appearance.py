"""Test a private, disposable account with two launches. No real lock requests."""
from pathlib import Path
import json
import os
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
library='Library/Application Support/org.pacific.desktop/'
background=library+'Lock Screen/Background.rgba'
saved={}
start=subprocess.Popen

def prepare(command,**options):
    if command[0]=='dbus-run-session':
        home=Path(options['env']['HOME'])/'.local/share/pacific-native'
        (home/'Preferences').mkdir(mode=0o700,exist_ok=True)
        (home/'Pictures').mkdir(exist_ok=True)
        for key,data in saved.items():
            target=home/key
            target.parent.mkdir(parents=True,exist_ok=True)
            target.write_bytes(data)
            target.chmod(0o600)
        shutil.copyfile(picture,home/'Pictures/Blossom.png')
        (home/'Pictures/Broken.png').write_bytes(b'invalid')
        (home/'Screenshots').mkdir(exist_ok=True)
        shutil.copyfile(picture,home/'Screenshots/Capture.png')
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
    d('wait')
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
        shot('gallery')
        d('type',text='Blossom')
        d('key',keys='Return')
        d('key',keys='space')
        shot('preview')
        d('key',keys='Escape')
        d('key',keys='Return')
        expect('322')
        shot('personal')
        assert (home/background).stat().st_size==8424000
        assert (home/background).stat().st_mode & 0o777==0o600
        for path in (power,background):saved[path]=(home/path).read_bytes()
    else:
        shot('restored')
        control('Lagoon')
        expect('122')
        control('My Picture')
        expect('322')
        control('Replace Image…')
        d('type',text='Broken')
        d('key',keys='Return')
        d('key',keys='Return')
        time.sleep(1.4)
        shot('rejected')
        d('key',keys='Escape')
        assert (home/background).read_bytes()==saved[background]
        control('Remove…')
        click(698,518)
        expect('022')
        assert not (home/background).exists()
        shot('removed')
        control('Add Picture')
        d('key',keys='Escape')
        assert not (home/background).exists()
        shots=home/'Screenshots'
        d('key',keys='super+shift+3')
        for _ in range(80):
            if list(shots.glob('Screenshot *.png')):break
            time.sleep(.05)
        original,=shots.glob('Screenshot *.png')
        time.sleep(.8)
        d('drag',x=1170,y=780,to_x=922,to_y=249)
        expect('322')
        assert original.is_file() and (home/background).stat().st_size==8424000
        shot('dropped')
    d('key',keys='super+f')
    d('key',keys='super+a')
    d('type',text='Menu bar logo')
    d('key',keys='Return')
    time.sleep(.6)
    shot('logo-pane')
    desktop='Preferences/org.pacific.desktop.plist'
    def current():
        f=home/desktop
        return plistlib.loads(f.read_bytes())['values'].get('logo','') if f.is_file() else ''
    def pick(term):
        control('Choose Image…')
        shot('logo-gallery' if not restore else 'saved-logos')
        d('type',text=term)
        d('key',keys='Return')
        d('key',keys='Return')
        time.sleep(.7)
    if not restore:
        pick('Capture.png')
        logo=current()
        assert logo.startswith('icon-'),logo
        copy=library+'Logos/'+logo+'.rgba'
        assert (home/copy).stat().st_size==192*192*4 and (home/copy).stat().st_mode & 0o777==0o600
        saved[copy]=(home/copy).read_bytes()
        for f in (home/'Preferences').glob('*.plist'):saved[str(f.relative_to(home))]=f.read_bytes()
    else:
        logo=current()
        assert logo.startswith('icon-')
        d('key',keys='super+shift+3')
        time.sleep(1.2)
        d('drag',x=1170,y=780,to_x=850,to_y=355)
        time.sleep(.7)
        changed=current()
        assert changed.startswith('icon-') and changed!=logo,(changed,logo)
        d('move',x=949,y=716,seconds=.35)
        d('wait')
        pick('Saved Logo 2')
        assert current()==logo
        assert len(list((home/library/'Logos').glob('*.rgba')))==2
        shot('reused')
    assert (home/'Pictures/Blossom.png').read_bytes()==picture.read_bytes()
    assert 'Traceback' not in d.logs()

os.environ['PATH']=str(source/'windowserver')+os.pathsep+os.environ['PATH']
with patch.object(subprocess,'Popen',prepare):
    for restore in (False,True):
        with NativeSandbox(source,width=1280,height=860,dark=not restore,samples=False,
                           settings=dict(loginApps='settings',reduceMotion=1,aiNoWeekly=1,logoStill=1,dock_hide=1,captureFolder='Screenshots'),
                           extra={'PACIFIC_TEST_CONTROLS':'1'}) as desk:
            try:check(desk,restore)
            except Exception:
                desk('look',path=str(out/'failure.png'))
                print(desk.logs(15))
                raise
print('Gallery, preview, cancel, screenshot drops, restart, logo reuse, bad image and removal passed.')
