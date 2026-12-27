"""Real pacman-conf on private files. Never modify host repositories or remove packages."""
from pathlib import Path
import subprocess,sys,tempfile,unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_management as m

SAMPLE=b"""[options]
Architecture = auto
SigLevel = Required DatabaseOptional
[core]
Server = https://example.invalid/$repo/os/$arch
[extra]
Server = https://example.invalid/$repo/os/$arch
# Keep local comments
#[multilib]
#Include = /etc/pacman.d/mirrorlist
"""


class Repo(unittest.TestCase):
    def setUp(self):
        self.dir=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.file=self.dir/"pacman.conf"
        self.file.write_bytes(SAMPLE)
        self.backup=self.dir/"backup"
        self.enterContext(patch.object(m,"multilib_unused",return_value=True))

    def edit(self,action):
        return m.configure(self.file,self.backup,action,m.digest(self.file.read_bytes()))

    def test_real_config_and_restore(self):
        self.edit("mirror")
        current=self.file.read_bytes()
        self.assertIn(b"https://fastly.mirror.pkgbuild.com/",current)
        self.assertIn(b"# Keep local comments",current)
        self.assertEqual(m.repos(self.file),["core","extra"])
        self.edit("restore")
        self.assertEqual(self.file.read_bytes(),SAMPLE)
        self.edit("enable")
        self.assertIn("multilib",m.repos(self.file))
        with patch.object(m,"multilib_unused",return_value=False):
            self.assertRaises(ValueError,self.edit,"disable")
            self.assertRaises(ValueError,self.edit,"restore")
        self.edit("disable")
        self.assertEqual(m.repos(self.file),["core","extra"])
        self.edit("restore")
        self.assertIn("multilib",m.repos(self.file))

    def test_stale_or_unsafe(self):
        for action in ("remove core","remove extra","disable","server http://example.invalid","restore"):
            self.assertRaises((OSError,ValueError),self.edit,action)
        self.assertRaises(ValueError,m.configure,self.file,self.backup,"enable","stale")
        self.assertEqual(self.file.read_bytes(),SAMPLE)
        for bad in (SAMPLE.replace(b"Required",b"Never"),SAMPLE.replace(b"https:",b"http:"),SAMPLE+b"[unrecognized]\nServer = https://example.invalid\n"):
            self.file.write_bytes(bad)
            self.assertRaises(ValueError,self.edit,"enable")
            self.assertEqual(self.file.read_bytes(),bad)
        self.file.write_bytes(SAMPLE)
        self.edit("mirror")
        new=self.file.read_bytes()
        self.file.write_bytes(new+b"# external change\n")
        self.assertRaises(ValueError,self.edit,"restore")
        self.file.write_bytes(new)
        self.backup.write_bytes(b"damaged")
        self.assertRaises(ValueError,self.edit,"restore")
        self.assertEqual(self.file.read_bytes(),new)

    def test_validation_and_backup_failure_do_not_replace(self):
        with patch.object(m,"validate",side_effect=[None,ValueError()]):
            self.assertRaises(ValueError,self.edit,"mirror")
        self.assertFalse(self.backup.exists())
        self.backup.mkdir()
        self.assertRaises(OSError,self.edit,"mirror")
        self.assertEqual(self.file.read_bytes(),SAMPLE)


class Removal(unittest.TestCase):
    def test_review_only_explicit_noncritical_leaf_gui(self):
        valid={"Name":"demo","Version":"1.0-1","Required By":"None","Install Reason":"Explicitly installed","Groups":"None"}
        self.assertTrue(m.eligible(valid,["demo 1.0-1"],["usr/bin/demo"]))
        for name in ("pacific-native","pacific-shell","pacific-swift","pacific-admin","pacman","linux","systemd","glibc","sudo","bash","networkmanager","gnome-calculator","-dd","x y"):
            self.assertFalse(m.eligible({**valid,"Name":name},[name+" 1.0-1"],[]),name)
        for overrides in ({"Required By":"other"},{"Install Reason":"Installed as a dependency for another package"},{"Groups":"base"},{"Version":""}):
            self.assertFalse(m.eligible({**valid,**overrides},["demo 1.0-1"],[]))
        for plans in ([],["different"],["demo 1.0-1","other 2"]):
            self.assertFalse(m.eligible(valid,plans,[]))
        for file in ("etc/pam.d/demo","usr/lib/systemd/system/helper.service","usr/lib/modules/unused","usr/bin/pacman"):
            self.assertFalse(m.eligible(valid,["demo 1.0-1"],[file]))
    def test_recheck_refuses_changes_and_never_cascades(self):
        with patch.object(m,"inspect_package",return_value=({},("demo","1.0-1"))) as inspect,patch.object(m.subprocess,"run") as run:
            self.assertRaises(ValueError,m.remove,"example","demo","old")
            run.assert_not_called()
            m.remove("example","demo","1.0-1")
            self.assertEqual(run.call_args.args[0],["/usr/bin/pacman","-R","--","demo"])
            inspect.return_value=({},None)
            self.assertRaises(ValueError,m.remove,"example","demo","1.0-1")
            self.assertEqual(run.call_count,1)

    def test_token_cancellation_and_no_replay(self):
        from unittest.mock import Mock
        import os
        review=m.Review()
        apps=Mock(shared={},children={},files={})
        with patch.object(m,"inspect_package",return_value=({"Package":"demo"},("demo","1"))),patch.dict(os.environ,PACIFIC_TEST="1"),patch.object(m.subprocess,"run") as run:
            result=review.handle(apps,"inspectPackage","blender",lambda:False)
            token=result.split("operation\t")[1].split("\t")[0]
            self.assertIn("Nothing changed",review.handle(apps,"applyPackage",token,lambda:False))
            self.assertRaises(ValueError,review.handle,apps,"applyPackage",token,lambda:False)
            run.assert_not_called()
