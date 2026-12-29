import runpy,sys,os
from pathlib import Path
if os.getppid()!=1 or "arc_fixture=1" not in Path("/proc/cmdline").read_text().split():
    sys.exit("Only inside the disposable PCI fixture")
m=runpy.run_path('/nautica-arc')
a=m['transition'].__globals__
bus=Path('/sys/bus/pci/devices')
def info(p): return (p/'vendor').read_text().strip()+":"+(p/'device').read_text().strip()
pci=[p for p in sorted(bus.iterdir()) if info(p)=='0x1b36:0x0005']
print('Guest PCI',[(p.name,info(p)) for p in sorted(bus.iterdir())])
assert len(pci)==2
def fixture():
    ids={}
    for p in pci:
        assert info(p)=='0x1b36:0x0005'
        group=(p/'iommu_group').resolve(strict=True)
        assert [i.name for i in (group/'devices').iterdir()]==[p.name]
        ids[p.name]=group.name
    return ids
a['PAIR']=dict.fromkeys(fixture())
a['inventory']=fixture
print('Virtual devices only',fixture())
def act(x):
    os.environ['SUDO_UID']='1000';sys.argv=['nautica-arc',x];a['main']()
    for p in pci:print(p.name,'driver',a['driver'](p),'override',a['override'](p))
def unprivileged_access():
    pid=os.fork()
    if pid==0:
        os.setgroups([])
        os.setgid(1000)
        os.setuid(1000)
        for group in fixture().values():
            with a['reserve'](group):pass
        os._exit(0)
    assert os.waitpid(pid,0)==(pid,0)
    print('Both groups accessible by desktop UID')
act('attach')
act('attach')
unprivileged_access()
if Path('/nested').exists():
    runpy.run_path('/nested')['test'](act,pci,unprivileged_access)
with a['reserve'](list(fixture().values())[-1]):
    try:act('detach')
    except RuntimeError as e:
        print('Busy group refused',e)
        assert all(a['driver'](p)=='vfio-pci' for p in pci)
    else:raise AssertionError
act('detach')
act('detach')
permission=a['access_for']
def fail(fd,uid):raise PermissionError('injected ACL failure')
a['access_for']=fail
try:act('attach')
except PermissionError:pass
else:raise AssertionError
a['idle']()
assert not (a['STATE']/'pair.json').exists()
print('Rollback checked')
a['access_for']=permission
act('attach')
unprivileged_access()
act('detach')
a['idle']()
print('ARC-FIXTURE-PASS',flush=True)
