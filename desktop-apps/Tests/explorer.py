"""Use disposable files. Cross-read every save with a second parser."""
from pathlib import Path
import datetime as dt
import json, plistlib, subprocess as sp, sys, tempfile

worker=Path(sys.argv[1]).absolute()/"Plist Explorer.app/Contents/Helpers/worker"
def run(action,path,doc=None,fail=False):
    p=sp.run([worker,action,path],input=json.dumps(doc).encode() if doc else None,capture_output=True,timeout=10)
    assert bool(p.returncode)==fail,(p.returncode,p.stdout[:160],p.stderr[:160])
    if not fail:return json.loads(p.stdout)

with tempfile.TemporaryDirectory() as folder:
    root=Path(folder)
    for fmt in (plistlib.FMT_XML,plistlib.FMT_BINARY):
        path=root/"example.plist"
        content={'Group':[True,False,{},['é & <',-28,1.125,0,b'\x01\xf8',dt.datetime(2026,12,24,12,1,2)]],'title':'Hello'}
        path.write_bytes(plistlib.dumps(content,fmt=fmt))
        data=run('read',path)
        assert data['binary']==(fmt==plistlib.FMT_BINARY)
        data['rows'][-1]['value']='Updated'
        content['title']='Updated'
        saved=run('save',path,data)
        assert plistlib.loads(path.read_bytes())==content
        assert path.read_bytes().startswith(b'bplist00')==data['binary']
        before=path.read_bytes()
        run('save',path,data,True)
        for kind,value in [('Boolean','maybe'),('Data','1z'),('Integer','1.5'),('Real','NaN'),('Date','2026-02-30T01:02:03Z')]:
            saved['rows'][-1].update(kind=kind,value=value)
            run('save',path,saved,True)
        saved['rows'][-1].update(key='Group',kind='String')
        run('save',path,saved,True)
        assert path.read_bytes()==before
        saved=run('read',path)
        saved.update(binary=not saved['binary'],digest='')
        target=root/('copy-'+fmt.name+'.plist')
        run('save',target,saved)
        run('save',target,saved,True)
        assert plistlib.loads(target.read_bytes())==content
    for invalid in (plistlib.dumps(dt.datetime(2026,1,1,microsecond=500000),fmt=plistlib.FMT_BINARY),
                    b'<plist><dict><key>x</key><true/><key>x</key><false/></dict></plist>',
                    b'<plist><string>x</string><false/></plist>',b'', b'garbage',b'bplist00',b'<plist><dict>'):
        target.write_bytes(invalid)
        run('read',target,fail=True)
    link=root/'alias.plist';link.symlink_to(path)
    run('read',link,fail=True)
    print("XML, binary, typed values, nested edits, conversion, bad input, collisions, stale saves and links passed.")
