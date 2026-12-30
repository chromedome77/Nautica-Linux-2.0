"""Render real lock surfaces only on fresh headless Wayland displays."""
import os
from pathlib import Path
import signal
import subprocess as sp
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import lock_service as lock

def wait(test):
    until=time.monotonic()+6
    while not test():
        if time.monotonic()>until:raise TimeoutError('headless lock')
        time.sleep(.05)

def capture(out,style):
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)
        env=dict(HOME=tmp,XDG_RUNTIME_DIR=tmp,PATH='/usr/bin',LANG='C.UTF-8',WLR_BACKENDS='headless',
                 WLR_HEADLESS_OUTPUTS='1',WLR_RENDERER='pixman',WLR_LIBINPUT_NO_DEVICES='1',GDK_BACKEND='wayland',
                 DBUS_SESSION_BUS_ADDRESS='unix:path='+tmp+'/no-bus')
        conf=root/'config'
        conf.mkdir()
        (conf/'rc.xml').write_text('<labwc_config/>')
        server=sp.Popen(['labwc','-C',conf],env=env,start_new_session=True,stdout=sp.DEVNULL)
        try:
            wait((root/'wayland-0').is_socket)
            env['WAYLAND_DISPLAY']='wayland-0'
            sp.run(['wlr-randr','--output','HEADLESS-1','--custom-mode','1280x800@60Hz'],env=env,check=True)
            os.environ['XDG_RUNTIME_DIR']=tmp
            os.environ['HOME']=tmp
            if style.startswith(b'3'):
                from host.media.profile_picture import decode
                raw=decode((lock.HERE.parent/'assets/LumenOS-Wallpaper-Light.png').read_bytes(),'PNG',True)
                path=root/'.local/share/pacific-native/.art-lock'
                path.parent.mkdir(parents=True)
                path.write_bytes(raw)
            lock.apply_look(style)
            assert (lock.folder()/'appearance').read_bytes()==style
            with sp.Popen([lock.LOCKER,*lock.look(),'-L','/usr/bin/touch '+tmp+'/ready'],env=env,stdin=sp.DEVNULL) as locker:
                try:
                    wait((root/'ready').is_file)
                    time.sleep(.6)
                    assert locker.poll() is None
                    sp.run(['grim',out],env=env,check=True,timeout=4)
                finally:
                    locker.terminate()
                    try:locker.wait(2)
                    except sp.TimeoutExpired:locker.kill()
        finally:
            if server.poll() is None:os.killpg(server.pid,signal.SIGTERM)
            server.wait(5)

if __name__=='__main__':
    folder=Path(sys.argv[1]).absolute()
    folder.mkdir(mode=0o700,exist_ok=True)
    for name,code in [('Graphite',b'010'),('Lagoon',b'101'),('Dusk',b'222'),('Personal',b'312')]:
        capture(folder/(name+'.png'),code)
        print(name,'rendered')
