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

    def test_remove_one_custom_source_and_restore_exact_configuration(self):
        other=b"[vendor]\nServer = https://example.invalid/apps\n# vendor comment\n"
        original=SAMPLE+other+b"[another]\nServer = https://example.invalid/tools\n"
        self.file.write_bytes(original)
        for name in ("core","extra","multilib","options","unknown","vendor:extra","vendor\n"):
            self.assertRaises(ValueError,self.edit,"drop:"+name)
        self.edit("drop:vendor")
        self.assertEqual(m.repos(self.file),["core","extra","another"])
        self.assertIn(b"# vendor comment",self.file.read_bytes())
        self.assertRaises(ValueError,self.edit,"drop:vendor")
        self.edit("restore")
        self.assertEqual(self.file.read_bytes(),original)

    def test_no_changes_to_unsupported_repositories(self):
        for name,section in (("extra-testing",b"Server = https://example.invalid"),("vendor",b"Server = http://example.invalid"),
                             ("vendor",b"Server = https://example.invalid\nSigLevel = Never")):
            data=SAMPLE+b"["+name.encode()+b"]\n"+section+b"\n"
            self.file.write_bytes(data)
            self.assertRaises(ValueError,self.edit,"drop:"+name)
            self.assertEqual(self.file.read_bytes(),data)
        child=self.dir/"included"
        child.write_bytes(b"[vendor]\nServer = https://example.invalid\n")
        self.file.write_bytes(SAMPLE+b"Include = "+bytes(child)+b"\n")
        self.assertRaises(ValueError,self.edit,"drop:vendor")
        self.assertFalse(self.backup.exists())

    def test_pause_resume_epoch_preserves_other_settings(self):
        data=SAMPLE.replace(b"[options]",b"[options]\nIgnorePkg = manual other-*")
        self.file.write_bytes(data)
        with patch.object(m,"inspect_package",return_value=({},("demo","1:2-3"))):
            self.assertRaises(ValueError,self.edit,"pause:demo:demo:1:2-2")
            self.edit("pause:demo:demo:1:2-3")
            self.assertTrue(m.ignored(self.file,"demo"))
            self.assertTrue(m.ignored(self.file,"other-one"))
            self.assertEqual(m.paused(self.file.read_bytes()),["demo"])
            self.assertRaises(ValueError,self.edit,"pause:demo:demo:1:2-3")
            self.assertRaises(ValueError,self.edit,"resume:manual")
            self.assertRaises(ValueError,self.edit,"resume:demo\nIgnorePkg = core")
            self.edit("resume:demo")
            self.assertFalse(m.ignored(self.file,"demo"))
            self.assertEqual(self.file.read_bytes(),data)
            self.edit("restore")
            self.assertTrue(m.ignored(self.file,"demo"))

    def test_pause_rechecks_package_and_configuration(self):
        with patch.object(m,"inspect_package",return_value=({},None)):
            self.assertRaises(ValueError,self.edit,"pause:demo:demo:1")
        with patch.object(m,"inspect_package",return_value=({},("demo","1"))):
            self.file.write_bytes(SAMPLE.replace(b"[options]",b"[options]\nIgnorePkg = de*"))
            self.assertRaises(ValueError,self.edit,"pause:demo:demo:1")
            self.assertRaises(ValueError,m.configure,self.file,self.backup,"pause:demo:demo:1",m.digest(SAMPLE))
        self.assertFalse(self.backup.exists())

    def test_package_review_matches_approved_action_and_rejects_newly_busy_app(self):
        from unittest.mock import Mock
        apps=Mock(shared={})
        apps.busy.return_value=False
        review=m.Review()
        self.enterContext(patch.object(m,"CONFIG",self.file))
        self.enterContext(patch.object(m,"BACKUP",self.backup))
        meta={"Package":"demo","Installed version":"1","Source":"extra"}
        def inspect(pkg):return dict(meta),(pkg,"1"),"blender"
        self.enterContext(patch.object(m,"inspect_by_name",side_effect=inspect))
        self.enterContext(patch.object(m,"inspect_package",return_value=(meta,("demo","1"))))
        def approval(args,why,stopped):
            m.configure(self.file,self.backup,*args)
            return "Change completed."
        approve=self.enterContext(patch.object(m,"approve",side_effect=approval))
        def check(key):return review.handle(apps,"inspectPackage",key,lambda:False)
        def apply(token):return review.handle(apps,"applyPackage",token,lambda:False)
        def token(prefix):return next(k for k,(_,a,_) in review.pending.items() if a[0].startswith(prefix))
        self.assertRaises(ValueError,check,"package:--help")
        rows=check("package:demo")
        self.assertIn("Pause Updates…",rows)
        self.assertIn("Uninstall…",rows)
        remove=token("remove")
        apps.busy.side_effect=lambda key:key=="blender"
        self.assertRaises(ValueError,apply,remove)
        approve.assert_not_called()
        self.assertNotIn("Uninstall…",check("package:demo"))
        pause=token("pause:")
        self.assertIn("Resume Updates…",apply(pause))
        self.assertRaises(ValueError,apply,pause)
        self.assertIn("package\tPaused updates\tdemo",check("repositories"))
        check("package:demo")
        self.assertIn("Pause Updates…",apply(token("resume:")))
        self.assertEqual(self.file.read_bytes(),SAMPLE)

    def test_review_custom_source_lists_packages_and_one_removal(self):
        self.file.write_bytes(SAMPLE+b"[vendor]\nServer = https://example.invalid/\n")
        real=m.read
        def query(*cmd):
            if cmd[0]=="pacman":return "demo\nignored" if cmd[1]=="-Slq" else "demo\nother"
            return real(*cmd)
        buttons=[]
        with patch.object(m,"CONFIG",self.file),patch.object(m,"BACKUP",self.backup),patch.object(m,"read",side_effect=query):
            self.assertEqual(m.repository_review({},buttons),[("Available from vendor","demo")])
            self.assertTrue(m.application_source("vendor"))
        self.assertEqual([b[2][0] for b in buttons],["drop:vendor"])
        self.assertIn("vendor",buttons[0][1])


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
        apps.busy.return_value=False
        self.enterContext(patch.object(m,"ignored",return_value=True))
        self.enterContext(patch.object(m,"validate"))
        with patch.object(m,"inspect_package",return_value=({"Package":"demo"},("demo","1"))),patch.dict(os.environ,PACIFIC_TEST="1"),patch.object(m.subprocess,"run") as run:
            result=review.handle(apps,"inspectPackage","blender",lambda:False)
            token=result.split("operation\t")[1].split("\t")[0]
            self.assertIn("Nothing changed",review.handle(apps,"applyPackage",token,lambda:False))
            self.assertRaises(ValueError,review.handle,apps,"applyPackage",token,lambda:False)
            run.assert_not_called()


class AppReview(unittest.TestCase):
    def setUp(self):
        import os,plistlib
        from host.apps import app_service,own_apps,shared_apps
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ,HOME=str(self.home),PACIFIC_TEST="0",XDG_RUNTIME_DIR=str(self.home)))
        self.apps=app_service.Controller()
        self.app=self.home/"Applications/Games/Example.app"
        self.launcher="local.example.Game"
        self.exe=self.app/"Contents/MacOS/Example"
        self.exe.parent.mkdir(parents=True)
        self.exe.touch(mode=0o755)
        self.plist=self.app/"Contents/Info.plist"
        self.plist.write_bytes(plistlib.dumps(dict(CFBundleName="Example",CFBundleExecutable="Example",
            CFBundleIdentifier=self.launcher,CFBundleDeveloperName="Example Studio",CFBundleShortVersionString="1.2.3",CFBundleVersion="7")))
        self.entry=self.home/".local/share/applications"/(self.launcher+".desktop")
        self.entry.parent.mkdir(parents=True)
        self.entry.write_text("[Desktop Entry]\nX-Pacific-Bundle="+str(self.app)+"\n")
        self.item=shared_apps.Shared(self.launcher,"Example",("/usr/bin/pacific","open",str(self.app)),str(self.home))
        self.enterContext(patch.object(shared_apps,"scan",side_effect=lambda *args:{self.item.key:self.item} if self.app.is_dir() else {}))
        self.apps.look()
        self.copies=own_apps

    def review(self):
        return self.apps.review.handle(self.apps,"inspectPackage",self.item.key,lambda:False)

    def apply(self,token):
        return self.apps.review.handle(self.apps,"applyPackage",token,lambda:False)

    def test_original_and_copy_do_not_hide_each_other(self):
        self.copies.copy(self.home,self.item)
        self.apps.look()
        result=self.review()
        self.assertIn("Developer\tExample Studio",result)
        self.assertIn("Version\t1.2.3",result)
        self.assertIn("Build\t7",result)
        actions={row.split("\t")[2]:row.split("\t")[1] for row in result.splitlines() if row.startswith("trash\t")}
        self.assertEqual(set(actions),{"Uninstall…","Remove Copy…"})
        self.assertEqual(self.apply(actions["Remove Copy…"]),"trashed")
        self.assertTrue(self.app.is_dir())
        self.assertFalse(self.apps.copied)
        self.assertRaises(ValueError,self.apply,actions["Uninstall…"])
        self.assertIn("Uninstall…",self.review())

    def test_recheck_refuses_changed_or_linked_bundle_and_running_app(self):
        token=self.review().split("trash\t")[1].split("\t")[0]
        self.exe.touch()
        self.assertRaises(PermissionError,self.apply,token)
        self.apps.files[1]=("different",None)
        self.assertIn("Uninstall…",self.review())
        self.apps.files[1]=(self.item.key,None)
        self.assertNotIn("trash\t",self.review())
        self.apps.files.clear()
        self.app.rename(self.home/"Elsewhere")
        self.app.symlink_to(self.home/"Elsewhere")
        self.assertNotIn("trash\t",self.review())
        self.assertTrue(self.exe.exists())

    def test_verified_package_path_and_protected_desktop(self):
        with patch.object(m,"read",return_value="demo") as read:
            for binary in ("demo","/usr/bin/demo","/usr/lib/demo/runner"):
                self.assertTrue(m.packaged_program(binary,"demo"))
            for binary in ("/usr/lib/other/runner","/usr/lib/demo/../runner","/tmp/demo","/usr/bin/../demo","-v"):
                self.assertFalse(m.packaged_program(binary,"demo"))
            read.return_value="different"
            self.assertFalse(m.packaged_program("/usr/lib/demo/runner","demo"))
        result=self.apps.review.handle(self.apps,"inspectPackage","files",lambda:False)
        self.assertIn("Built into the desktop",result)
        self.assertIn("detail\tBuild\t",result)
        self.assertNotIn("operation\t",result)
