import json, os, subprocess, sys, tempfile, time
from pathlib import Path

exe = sys.argv[1]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    def run(*opts):
        return json.loads(subprocess.check_output([exe, '--json', *opts, '--', root]))
    assert run()['count'] == 0
    active = root/'Work'/'Live'
    active.mkdir(parents=True)
    osdir = root/'NauticaOS'
    osdir.mkdir()
    (osdir/'Native').symlink_to(active)
    (active/'system').write_bytes(bytes(32768))
    (root/'copy').hardlink_to(active/'system')
    (root/'loop').symlink_to(root)
    (root/'Work'/'test').write_bytes(bytes(8192))
    disk = root/'.archive.qcow2'
    disk.write_bytes(bytes(4096))
    with disk.open('ab') as f:
        f.truncate(1 << 32)
    old = int(time.time())-9*86400
    os.utime(disk,(old,old))
    (root/'tiny.img').write_bytes(b'boot')
    (root/'new.RAW').touch()
    os.truncate(root/'new.RAW',16*1024**2)
    r=run('--outside','--catalog')
    assert r['files']==4 and r['skipped']==0 and len(r['images'])==2
    assert run()['files']==5
    assert sum(r['sizes'])==r['bytes']==sum(i['bytes'] for i in r['rows'])
    assert run('--outside','--within','Work')['files']==1
    assert run('--images','--days','7')['rows'][0]['name']=='new.RAW'
    a=run('--images','--older','7')
    assert a['count']==1 and a['bytes']==disk.stat().st_blocks*512
    assert a['rows'][0]['name']==disk.name and a['rows'][0]['mtime']==old
    assert run('--limit','1','--sort','oldest')['rows'][0]['name']==disk.name
    if os.geteuid():
        active.chmod(0)
        try:
            assert run()['skipped']==1
        finally:
            active.chmod(0o700)
    for args in [('--within','..'),('--outside','--within','Work/Live'),('--within','loop'),('--days','-1')]:
        assert subprocess.run([exe,*args,root],capture_output=True).returncode!=0
print("Disk Map · allocations, hard links, scope, depth, age and disk image checks passed")
