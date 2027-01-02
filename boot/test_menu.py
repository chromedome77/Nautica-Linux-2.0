"""Emulate the boot menu without mounting a partition or changing EFI variables."""
from pathlib import Path
import tempfile
import runpy
import unittest
from unittest.mock import patch

m=runpy.run_path(str(Path(__file__).with_name('nautica-menu')))
class Menu(unittest.TestCase):
    def setUp(self):
        td=tempfile.TemporaryDirectory()
        self.addCleanup(td.cleanup)
        self.root=Path(td.name)
        self.conf=self.root/'loader/entries'
        self.conf.mkdir(parents=True)
        self.default='arch.conf'
        for name in (m['OLD']-{'nautica-14-'+k+'.conf' for k in ['desk','console','menu','startup']})|m['KEEP']|{'arch.conf','arch-lts.conf','arch-safe.conf','other.conf'}:
            (self.conf/name).write_text('linux /vmlinuz-linux\ninitrd /initramfs-linux.img\noptions nautica.root=trial1\n')
        kit=self.root/'nautica-startup-1.4.2'
        kit.mkdir()
        for f in ['linux-lts','recovery-initrd','Nautica.efi']:(kit/f).write_bytes(b'fixture')
        for f in ['vmlinuz-linux','initramfs-linux.img']:(self.root/f).write_bytes(b'fixture')
        (self.conf/'nautica-142-menu.conf').write_text('efi /nautica-startup-1.4.2/Nautica.efi\n')
        (self.conf/'nautica-142-desk.conf').write_text('linux /nautica-startup-1.4.2/linux-lts\ninitrd /nautica-startup-1.4.2/recovery-initrd\n')
        self.original=self.contents()
    def contents(self):
        return {p.name:p.read_bytes() for p in self.conf.iterdir()}
    def apply(self,restore=False,fail=False):
        def select(key):
            if fail:raise OSError('EFI write failed')
            self.default=key
        with patch('os.sync'):
            m['change'](self.root,self.default,select,lambda:self.default,restore)
    def test_promote_and_restore(self):
        self.assertEqual(len(m['plan'](self.original)),18)
        self.apply()
        self.assertEqual(self.default,m['TRIAL'])
        self.assertEqual(set(self.contents()),m['KEEP']|{'arch.conf','arch-safe.conf','arch-lts.conf','other.conf'})
        self.apply()
        self.apply(True)
        self.assertEqual(self.original,self.contents())
        self.assertEqual(self.default,'arch.conf')
    def test_rollback(self):
        with self.assertRaises(OSError):self.apply(fail=True)
        self.assertEqual(self.original,self.contents())
    def test_missing_recovery(self):
        (self.root/'nautica-startup-1.4.2/linux-lts').unlink()
        with self.assertRaises(ValueError):self.apply()
        self.assertEqual(self.original,self.contents())
    def test_unfamiliar_entry(self):
        with self.assertRaises(ValueError):m['plan']([*self.original,'nautica-custom.conf'])
if __name__=='__main__':unittest.main()
