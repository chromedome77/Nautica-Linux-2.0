"""python3 -IB tests/settings.py target/release Desktop NativeRuntime output"""
import sys,time,runpy,shutil,tempfile
from pathlib import Path
sys.path.insert(0,sys.argv[2])
from pacificpilot.native import NativeSandbox

here=Path(__file__).resolve().parent
check=runpy.run_path(str(here/'check.py'))
out=Path(sys.argv[4]).resolve()
out.mkdir(exist_ok=True,parents=True)
with tempfile.TemporaryDirectory() as stage,check['service']('--lab') as (run,path):
    check['add'](run)
    run('con','up','Lagoon')
    runtime=Path(stage)/'pilot'
    shutil.copytree(sys.argv[3],runtime,symlinks=True)
    (runtime/'tests').mkdir(exist_ok=True)
    shutil.copyfile(here.parent/'pilot/network_samples.py',runtime/'tests/network_samples.py')
    with NativeSandbox(runtime,width=1640,height=900,dark=False,settings=dict(reduceMotion=1,dock_hide=1,aiNoWeekly=1,do_not_disturb=1),extra={'NAUTICA_LAB_SOCKET':str(path)}) as d:
        def shot(n):
            time.sleep(.6)
            d('look',path=str(out/(n+'.png')),cursor=False,scale=1,area=[379,118,882,695])
        def key(k):d('key',keys=k);time.sleep(.25)
        def click(x,y):d('click',x=x,y=y);time.sleep(.5)
        def state(name):
            for _ in range(20):
                if 'lab0:'+name in run('-t','-f','DEVICE,STATE','dev','status').splitlines():return
                time.sleep(.15)
            raise AssertionError((name,run('device','status')))
        try:
            time.sleep(2);key('super+space');d('type',text=':s network');time.sleep(.7);key('Return');time.sleep(2.5)
            shot('connected')
            click(784,278);shot('details')
            click(575,654);shot('confirm');click(994,506);time.sleep(1)
            shot('down');state('unavailable')
            assert 'disconnected' in run('dns','status')
            run('dns','query','link.nautica.test',fail=True)
            assert '192.0.2.31/24' not in run('dev','show','lab0')
            click(794,210);shot('profiles')
            click(1180,587);shot('saved')
            click(575,654);shot('review');click(994,506);time.sleep(1)
            shot('reconnected');state('connected')
            assert '192.0.2.31' in run('dns','query','link.nautica.test')
            assert '192.0.2.31/24' in run('dev','show','lab0')
            assert 'Traceback' not in d.logs()
            print('Native Settings: active lab, confirmed disconnect and restored profile passed')
        finally:
            (out/'pilot.log').write_text(d.logs())
