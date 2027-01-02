"""Pack a made-up build of a catalogued app, then install it with Naut in a temporary home."""
from pathlib import Path
import json,os,plistlib,shutil,subprocess,tempfile
root=Path(__file__).resolve().parents[1]/'Naut'
with tempfile.TemporaryDirectory() as tmp:
    tmp=Path(tmp)
    lib,home,app=tmp/'lib',tmp/'home',tmp/'Any name.app'
    lib.mkdir();home.mkdir();(app/'Contents').mkdir(parents=True)
    for name in ('naut','repository.py','catalog.json'):shutil.copy(root/name,lib)
    shutil.copy(root/'repo.conf',lib)
    meta=json.loads((lib/'catalog.json').read_text())['packages']['tern-chromium']
    version,build=meta['version'].rsplit('-',1)
    def info(v):(app/'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':meta['identifier'],'CFBundleShortVersionString':v,'CFBundleVersion':build}))
    def call(*args):return subprocess.run(args,env=dict(os.environ,HOME=str(home)),capture_output=True,text=True)
    def pack():return call(root/'pack',lib,'tern-chromium='+str(app))
    info('0.0.1')
    before=(lib/'catalog.json').read_bytes()
    assert pack().returncode and (lib/'catalog.json').read_bytes()==before
    info(version)
    (app/'link').symlink_to('/etc/passwd')
    assert pack().returncode and (lib/'catalog.json').read_bytes()==before
    (app/'link').unlink()
    archive=lib/'Packages/tern-chromium.tar.zst'
    assert not pack().returncode
    first=archive.read_bytes()
    assert not pack().returncode and archive.read_bytes()==first
    assert not call(lib/'naut','check','tern-chromium').returncode
    assert 'INSTALL tern-chromium' in call(lib/'naut','-S','tern-chromium','--dry-run').stdout
    archive.write_bytes(first+b'x')
    assert call(lib/'naut','check','tern-chromium').returncode
    print('Naut packing, refusals and verification passed')
