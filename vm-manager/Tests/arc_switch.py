"""Exercise the real pair policy against a disposable PCI tree. No privileged operations."""
import contextlib
import io
from importlib.machinery import SourceFileLoader
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

loader = SourceFileLoader("arc", str(Path(__file__).resolve().parents[1] / "nautica-arc"))
arc = importlib.util.module_from_spec(importlib.util.spec_from_loader("arc", loader))
loader.exec_module(arc)
gpu, audio = arc.PAIR


class Switch(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.held = set()
        self.busy = self.fail = None
        self.writes = []
        mocks = patch.multiple(arc, STATE=root, BUS=root/'pci', GROUPS=root/'groups', NODES=root/'nodes',
                               change=self.change, run=lambda *args: None, reserve=self.reserve,
                               access_for=self.access, safe_vfio=lambda: None)
        mocks.start()
        self.addCleanup(mocks.stop)
        self.bus = arc.BUS/'devices'
        for folder in (self.bus,arc.NODES,arc.BUS/'drivers'/'vfio-pci',arc.BUS/'drivers'/'nvidia'):
            folder.mkdir(parents=True)
        (arc.NODES/'vfio').symlink_to('/dev/null')
        for i,(k,(did,kind)) in enumerate({**arc.PAIR,'host':('0x2c02','0x030000')}.items()):
            p = root/'switch'/str(i)/k
            p.mkdir(parents=True)
            (self.bus/k).symlink_to(p)
            group = arc.GROUPS/str(26+i)
            (group/'devices').mkdir(parents=True)
            (group/'devices'/k).symlink_to(p)
            (p/'iommu_group').symlink_to(group)
            for key,value in dict(device=did,vendor='0x10de' if i==2 else '0x8086',boot_vga=str(int(i==2)),
                                  subsystem_vendor='0x1849',subsystem_device='0x6004',reset_method='flr bus',
                                  driver_override='(null)').items():
                (p/key).write_text(value)
            (p/'class').write_text(kind)
        (self.bus/'host/driver').symlink_to(arc.BUS/'drivers/nvidia')
        self.record = root/'pair.json'

    @contextlib.contextmanager
    def reserve(self, group):
        if group == self.busy:
            raise OSError("busy")
        self.held.add(group)
        try:
            yield group
        finally:
            self.held.remove(group)

    def access(self, group, uid):
        self.assertEqual(self.held, {'26','27'})
        self.assertEqual(uid, 1000)
        if self.fail == "acl":
            raise PermissionError

    def change(self, path, value):
        self.writes.append((path.name, value))
        if path.name == 'driver_override':
            path.write_text(value or '(null)')
            return
        link = self.bus/value/'driver'
        if path.name == 'bind':
            self.assertEqual(arc.override(link.parent),arc.VFIO)
            if self.fail == value:
                raise OSError('bind')
            link.symlink_to(path.parent)
        else:
            self.assertEqual(path.name, 'unbind')
            self.assertIn(arc.inventory()[value], self.held)
            link.unlink()

    def attach(self):
        arc.transition('attach',1000)

    def detach(self):
        arc.transition('detach',1000)

    def test_cycle_and_repeat(self):
        self.attach()
        self.assertTrue(self.record.exists())
        self.assertEqual([arc.driver(self.bus/k) for k in arc.PAIR],[arc.VFIO]*2)
        self.attach()
        self.detach()
        self.assertEqual([v for op,v in self.writes if op=='unbind'], [audio,gpu])
        self.detach()
        arc.idle()
        self.assertFalse(self.record.exists())

    def test_no_partial_detach_when_second_group_busy(self):
        self.attach()
        self.busy='27'
        self.writes.clear()
        with self.assertRaises(OSError):
            self.detach()
        self.assertFalse(self.held or self.writes)
        self.assertTrue(self.record.exists())

    def test_recover_after_interruption(self):
        self.attach()
        (self.bus/audio/'driver').unlink()
        with self.assertRaises(RuntimeError):
            self.attach()
        self.detach()
        arc.idle()

    def test_rollback(self):
        for self.fail in (gpu,audio,'acl'):
            with self.assertRaises(OSError):
                self.attach()
            arc.idle()
            self.assertFalse(self.record.exists() or self.held)

    def test_foreign_driver_or_override(self):
        for name in ('vfio-pci','nvidia'):
            link = self.bus/gpu/'driver'
            link.symlink_to(arc.BUS/'drivers'/name)
            for action in (self.attach,self.detach):
                with self.assertRaises(RuntimeError):
                    action()
            link.unlink()
        (self.bus/audio/'driver_override').write_text('other')
        with self.assertRaises(RuntimeError):
            self.attach()
        self.assertFalse(self.writes)

    def test_board_guards(self):
        for k,name,value in [(gpu,'boot_vga','1'),('host','boot_vga','0'),(gpu,'reset_method','bus'),
                             (audio,'subsystem_device','0x0000'),(gpu,'device','0x0000')]:
            p = self.bus/k/name
            was=p.read_text()
            p.write_text(value)
            with self.assertRaises(RuntimeError):
                self.attach()
            p.write_text(was)
        (arc.GROUPS/'26/devices/foreign').touch()
        with self.assertRaises(RuntimeError):
            self.attach()
        self.assertFalse(self.record.exists() or self.writes)

    def test_owner_and_driver_changes(self):
        self.attach()
        self.writes.clear()
        with self.assertRaises(RuntimeError):
            arc.transition('detach',1001)
        (self.bus/audio/'driver_override').write_text('foreign')
        with self.assertRaises(RuntimeError):
            self.detach()
        self.assertFalse(self.writes)

    def test_budget(self):
        mib=1<<20
        for hard,warning in ((8,True),(5119,True),(5120,False),(8192,False)):
            output=io.StringIO()
            with patch.dict(os.environ,XDG_RUNTIME_DIR=''),patch.object(arc.resource,'getrlimit',return_value=(8*mib,hard*mib)),contextlib.redirect_stdout(output):
                arc.lock_budget()
            self.assertIn(f"{hard} MiB",output.getvalue())
            self.assertEqual("Below" in output.getvalue(),warning)
        self.assertFalse(self.writes)

    def test_session_budget(self):
        if os.geteuid()==0:self.skipTest('Desktop PID lookup is disabled for root')
        pidfile=arc.STATE/'nautica-vm/libvirt/virtqemud.pid'
        pidfile.parent.mkdir(parents=True)
        pidfile.write_text(str(os.getpid()))
        output=io.StringIO()
        actual=arc.read
        def read(path):
            return 'virtqemud' if path==Path('/proc',str(os.getpid()),'comm') else actual(path)
        with patch.dict(os.environ,XDG_RUNTIME_DIR=str(arc.STATE)),patch.object(arc,'read',read), \
             patch.object(arc.resource,'prlimit',return_value=(8<<20,arc.resource.RLIM_INFINITY)) as query, \
             contextlib.redirect_stdout(output):
            arc.lock_budget()
            pidfile.write_text('stale')
            arc.lock_budget()
        query.assert_called_once_with(os.getpid(),arc.resource.RLIMIT_MEMLOCK)
        self.assertIn('VM Manager session locked-memory hard limit: unlimited.',output.getvalue())
        self.assertIn('Current process',output.getvalue())
        self.assertFalse(self.writes)

    def test_group_exclusion(self):
        with patch.object(arc.os,'open',side_effect=OSError("busy")):
            with self.assertRaises(RuntimeError),self.__class__.real_reserve('27'):
                self.fail("busy group")
    real_reserve = staticmethod(arc.reserve)


if __name__ == "__main__":
    unittest.main()
