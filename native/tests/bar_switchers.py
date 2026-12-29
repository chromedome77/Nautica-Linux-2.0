"""Exercise the status menus in disposable sessions. No sign-out requests or real accounts."""
import json
import plistlib
import shutil
import sys
import tempfile
import time
from pathlib import Path
from PIL import Image,ImageChops

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox
source=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)

def state():
    return json.loads((d.run/"pacific-pilot/navigation").read_text())
def shot(name,overlay):
    time.sleep(.48)
    path=out/(name+'.png')
    d('look',path=str(path),cursor=False)
    assert state()['overlay']==overlay,(name,state())
    with Image.open(path) as im:return im.convert('RGB')
def click(x,y):
    d('click',x=x,y=y)
    time.sleep(.22)
def key(keys):
    d('key',keys=keys)
    time.sleep(.17)
def count():
    path=d.home/'.local/share/pacific-native/Preferences/org.pacific.windowmanager.plist'
    return int(plistlib.loads(path.read_bytes())['values']['desktopCount'])
def blue(image,x):
    r,g,b=image.getpixel((x-12,14))
    return b>210 and r<55 and 84<g<164

def options(dark):
    return dict(desktopCount=3,dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1,desktop_icons=0,
                reduceTransparency=1,modules="Fast User Switching",**{'bar.base':1 if dark else 2,'bar.opacity':100})

with NativeSandbox(source,width=1136,height=624,settings=options(False),dark=False,samples=False) as d:
    d('move',x=600,y=400)
    before=shot('light','none')
    click(815,14)
    guest=shot('guest','widget')
    assert blue(guest,815)
    # One compact current-account row. No header, instructions, divider or trailing action.
    assert ImageChops.difference(before,guest).crop((790,111,983,197)).getbbox() is None
    key('Down');key('Return')
    shot('dismiss','none')
    click(781,14)
    desktops=shot('desktops','desktops')
    assert blue(desktops,781)
    key('Right');key('Return')
    other=shot('second','none')
    assert ImageChops.difference(before,other).crop((10,400,460,510)).getbbox()
    d.app('calculator')
    click(781,14)
    shot('windows','desktops')
    click(761,154)
    shot('moving','desktops')
    click(625,84)
    shot('moved','none')
    assert state()['app']=='math'
    key('ctrl+super+Right')
    shot('left','none')
    assert state()['app']=='desktop'
    click(781,14);click(841,154)
    shot('added','none')
    assert count()==4
    click(781,14);shot('four','desktops')
    click(801,245);shot('merged','none')
    assert count()==3
    click(781,14);click(721,154);shot('overview','overview')
    key('Escape')
    assert 'Traceback' not in d.logs()

# Simulate a seat by changing only the status and account providers of an isolated source copy.
with tempfile.TemporaryDirectory() as staging:
    root=Path(staging)
    native=root/'native'
    shutil.copytree(source,native)
    for folder in ('Packages','assets'):(root/folder).symlink_to(source.parent/folder)
    lock=native/'host/desktop/lock_service.ndesk'
    lock.write_text(lock.read_text().replace("    def open(self, place):",'''    def open(self, place):
        (place/"status").write_text("lock\\tmissing\\t10\\n")
        return'''))
    users=native/'host/system/user_accounts.py'
    users.write_text(users.read_text().replace('    def handle(self,fields,stopped):','''    def handle(self,fields,stopped):
        assert fields==["refresh","users"]
        return [("status","a"*24,"users",""),
                ("account",1000,"alex","Alex","/bin/bash",1,1,0),
                ("account",1001,"sam","Sam Rivera","/bin/bash",0,0,0),
                ("account",1002,"jules","Jules","/bin/bash",0,0,0)]'''))
    with NativeSandbox(native,width=1136,height=624,settings=options(True),dark=True,samples=False) as d:
        shot('dark','none')
        click(815,14)
        users=shot('users','widget')
        assert blue(users,815)
        click(840,69)
        shot('confirm','none')
        key('Return')
        shot('cancel','none')
        click(815,14)
        key('Down');key('Down');key('Return')
        shot('confirm-keys','none')
        key('Escape')
        click(815,14);shot('again','widget')
        key('Escape');shot('closed','none')
        assert 'Traceback' not in d.logs(),d.logs()
print("Account menu, keyboard and cancel, desktop previews, move, add, merge and overview passed.")
