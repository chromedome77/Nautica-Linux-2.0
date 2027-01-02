"""python3 -IB tests/settings_type.py /path/to/Desktop /path/to/built/Native"""
from pathlib import Path
import json
import plistlib
import subprocess
import sys
import time
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

project=Path(sys.argv[2]).resolve()
appearance='Preferences/org.pacific.appearance.plist'
previous=None
spawn=subprocess.Popen

def prepare(command,**options):
    if previous and command[0]=='dbus-run-session':
        path=Path(options['env']['HOME'])/'.local/share/pacific-native'/appearance
        path.parent.mkdir(mode=0o700,exist_ok=True)
        path.write_bytes(previous)
        path.chmod(0o600)
    return spawn(command,**options)

def check(desk,restore):
    home=desk.home/'.local/share/pacific-native'
    def until(probe,reason):
        for _ in range(100):
            result=probe()
            if result:return result
            time.sleep(.05)
        raise AssertionError(reason)
    def find(text):
        desk('key',keys='super+f')
        desk('type',text=text)
        desk('key',keys='Return')
        time.sleep(.45)
    def node(label):
        def match():
            path=home/'.test-controls'
            if path.exists():
                for n in json.loads(path.read_bytes())['nodes']:
                    if n['label'].startswith(label):return n
        return until(match,label)
    def choose(label):
        b=node(label)['bounds']
        desk('click',x=b['x']+b['w']//2,y=b['y']+b['h']//2)
        time.sleep(.25)
    def keyboard(label):
        target=node(label)['id']
        def focus():return json.loads((home/'.test-controls').read_bytes()).get('focus')
        for _ in range(32):
            before=focus()
            if before==target:
                desk('key',keys='space')
                time.sleep(.25)
                return
            desk('key',keys='Tab')
            until(lambda:focus()!=before,label)
        raise AssertionError(label)
    def expect(family,size,weight):
        def saved():
            values=plistlib.loads((home/appearance).read_bytes())['values']
            return [values.get(k) for k in ('systemFont','systemFontSize','systemFontWeight')]==[family,size,weight]
        until(saved,(family,size,weight))
        for label in ['Font '+family,'Text size '+str(size)+' pt','Weight '+weight]:
            assert node(label)['checked'],label
    desk.app('settings')
    time.sleep(.75)
    if not restore:
        find('Appearance')
        choose('System Font')
        expect('Inter',13,'Regular')
        keyboard('Font Noto Sans')
        choose('Text size 11 pt')
        choose('Weight Medium')
        expect('Noto Sans',11,'Medium')
        choose('Font Noto Serif')
        choose('Text size 15 pt')
        choose('Weight Bold')
        expect('Noto Serif',15,'Bold')
        choose('Done')
        node('System Font')
    else:
        find('Font size')
        expect('Noto Serif',15,'Bold')
        choose('Restore Defaults')
        expect('Inter',13,'Regular')
        choose('Displays')
        for value in (100,125,150,175,200):node(f'Scale {value}%')
        active=100
        assert node('Scale 100%')['checked']
        keyboard('Scale 150%')
        # The disposable service rejects real changes. The highlight must follow the host.
        assert node(f'Scale {active}%')['checked']
        find('DPI')
        assert node(f'Scale {active}%')['checked']
    assert 'Traceback' not in desk.logs()
    return (home/appearance).read_bytes()

with patch.object(subprocess,'Popen',prepare):
    for repeat in (False,True):
        with NativeSandbox(project,width=1280,height=860,dark=repeat,samples=False,
                           settings=dict(aiNoWeekly=1,logoStill=1,dock_hide=1),
                           extra={'PACIFIC_TEST_CONTROLS':'1'}) as desk:
            previous=check(desk,repeat)
print('Font preview controls, persistence, reset, display presets and host rejection passed.')
