"""Test Nautica installation and path discovery under a temporary system root."""
from pathlib import Path
import os,pwd,subprocess,tempfile
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(['python3','-IB',root/'Naut/build.py',tmp],check=True)
    volume=Path(tmp)/'nautica'
    home=volume/'Users'/pwd.getpwuid(os.getuid()).pw_name
    home.mkdir(parents=True)
    tools=volume/'System/Applications/Utilities'
    assert not (tools/'naut').is_symlink()
    env=dict(os.environ,HOME=tmp,PATH=str(tools)+':/usr/bin')
    def call(*args):
        return subprocess.check_output(['naut',*args],env=env,cwd=tmp,text=True)
    assert 'tern apps' in call('-Ss','tern')
    assert str(home/'Applications/Tern.app') in call('-S','tern','--dry-run')
    assert str(home/'.local/bin/naut') in call('links','--dry-run')
    assert not any(home.iterdir())
    print('Naut system path and account isolation passed')
