"""All launches are simulated. No host app, account or service is modified."""
import json
import os
from pathlib import Path
import socket
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service as service
from host.desktop import front_service
from broker import resolve


class Exceptions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.controller = service.Controller()
        self.controller.home = self.root
        self.addCleanup(self.controller.close)
        self.fill_screen = service.fill_screen
        for mock in [patch.object(service,"audit"),patch.object(service,"fill_screen"),patch.object(service,"display",return_value="/private/wayland"),
                     patch.object(service,"trusted",side_effect=lambda path,program=True:str(path)),patch.dict(os.environ,
                         XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0",LD_PRELOAD="untrusted",DISPLAY=":99")]:
            mock.start()
            self.addCleanup(mock.stop)

    def ask(self, packet):
        return self.controller.handle(packet.encode(),lambda:False).splitlines()[0].split("\t")

    def trust(self,key):
        _,stamp=self.controller.spec(key)
        self.assertEqual(self.ask(f"access {key}\t{stamp}\taccount")[0],"changed")

    def test_shared_clipboard_switch_applies_to_launch_and_open_with(self):
        c=self.controller
        root=self.root/"Applications/Sheet.app"
        program=root/"Contents/Linux/Sheet"
        program.parent.mkdir(parents=True)
        program.write_bytes(b"\x7fELFswift5_types")
        program.chmod(0o755)
        app=service.shared_apps.Shared("sheet","Sheet",("/usr/bin/pacific","open",str(root)),str(self.root))
        c.shared[app.key]=app
        handler=dict(id=app.launcher,name=app.name,argv=app.argv,folder=app.folder)
        def allowed(service_):
            return service_.policy(app.key,service_.spec(app.key,app)[1],app.argv,app.launcher).clipboard
        self.assertEqual(allowed(c),service.access.Clipboard.BOTH)
        with patch.object(c,"spawn",side_effect=lambda *a:Mock()),patch.object(c,"catalogue",return_value=handler),patch.object(service,"stop"):
            c.target("text/plain","test")
            self.assertEqual(c.spawn.call_args.args[1]["PACIFIC_APP_CLIPBOARD"],"1")
            self.assertEqual(self.ask("shareClipboard 0"),["changed"])
            other=service.Controller()
            other.home=self.root
            self.assertEqual(allowed(other),service.access.Clipboard.OFF)
            c.target("text/plain","test")
            self.assertNotIn("PACIFIC_APP_CLIPBOARD",c.spawn.call_args.args[1])
            self.assertNotIn("PACIFIC_APP_COPY_OUT",c.spawn.call_args.args[1])
            self.assertEqual(self.ask("shareClipboard 1"),["changed"])
            self.assertEqual(allowed(other),service.access.Clipboard.BOTH)
            c.close()

    def test_offline_default_and_no_account_retry(self):
        import json
        _,stamp=self.controller.spec("mpv")
        self.assertEqual(self.ask("access mpv\twrong\taccount")[0],"denied")
        self.assertEqual(self.ask("access mpv\t"+stamp+"\tunknown")[0],"denied")
        with patch.object(self.controller,"spawn") as spawn,patch.object(service,"stop"):
            spawn.return_value.poll.return_value=1
            self.assertEqual(self.ask("open mpv")[0],"started")
            command,env,runtime=spawn.call_args.args
            self.assertEqual(command[0],str(service.HERE/"windowserver/labwc"))
            self.assertNotIn("PACIFIC_APP_CLIPBOARD",env)
            self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",env)
            self.assertFalse(json.loads((runtime/"plan.json").read_text())["network"])
            self.ask("timeout")
            self.assertEqual(spawn.call_count,1)
        self.assertEqual(self.ask(f"access mpv\t{stamp}\tnetwork")[0],"changed")
        self.assertEqual(self.controller.grants.mode("mpv",stamp),"network")
        self.assertEqual(self.controller.grants.mode("mpv","changed"),"isolated")
        self.assertEqual(self.controller.grants.mode("mpv",stamp),"isolated")

    def test_browser_defaults_match_status_launch_and_web_links(self):
        c=self.controller
        with patch.object(c,"look"),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            for program in service.app_sandbox.BROWSERS:
                with self.subTest(program=program),patch.object(service.os,"access",return_value=True):
                    app=service.shared_apps.Shared("sample","Sample",(program,),str(self.root))
                    c.shared={app.key:app}
                    c.next_launch=0
                    spawn.side_effect=lambda *args:Mock(poll=Mock(return_value=None))
                    self.assertIn("access\t"+app.key+"\tnetwork\t",c.status("refresh"))
                    self.assertEqual(self.ask("open "+app.key),["started"])
                    self.assertTrue(json.loads((spawn.call_args.args[2]/"plan.json").read_text())["network"])
                    item=dict(id=app.launcher,name=app.name,argv=[program],folder=str(self.root))
                    with patch.object(c,"catalogue",return_value=item):
                        for scheme in ("http","https"):
                            c.next_launch=0
                            url=scheme+"://example.invalid/page"
                            self.assertEqual(self.ask("link "+url),["refresh"])
                            plan=json.loads((spawn.call_args.args[2]/"plan.json").read_text())
                            self.assertEqual((plan["args"],plan["network"]),([program,url],True))
                        page=self.root/"file.htm"
                        page.touch()
                        c.target("text/html",page)
                        plan=json.loads((spawn.call_args.args[2]/"plan.json").read_text())
                        self.assertFalse(plan["network"])
                        self.assertIsNone(plan["store"])
                    self.assertFalse(c.grants.allowed)
                    self.assertIsNone(c.web_request)
                    c.close()

    def test_explicit_offline_survives_logout_and_network_restores_browser_default(self):
        c=self.controller
        app=service.shared_apps.Shared("firefox","Firefox",("/usr/lib/firefox/firefox",),"/")
        c.shared[app.key]=app
        item=dict(id=app.launcher,name=app.name,argv=app.argv,folder="/")
        _,stamp=c.spec(app.key,app)
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"look"),patch.object(c,"publish"),patch.object(c,"spawn") as spawn,patch.object(service,"stop"),patch.object(service.os,"access",return_value=True):
            change=f"access {app.key}\t{stamp}\t"
            self.assertEqual(self.ask(change+"isolated"),["changed"])
            c.close()
            self.assertEqual(c.mode(app.key,stamp),"isolated")
            self.assertEqual(self.ask("open "+app.key),["started"])
            self.assertFalse(json.loads((spawn.call_args.args[2]/"plan.json").read_text())["network"])
            c.next_launch=0
            notice,token,title=self.ask("link https://example.invalid")
            self.assertEqual((notice,title),("webPermission","Firefox"))
            self.assertEqual(self.ask("openOnline "+token),["refresh"])
            self.assertTrue(json.loads((spawn.call_args.args[2]/"plan.json").read_text())["network"])
            self.assertEqual(self.ask("openOnline "+token),["badlink"])
            self.assertEqual(c.mode(app.key,stamp),"isolated")
            self.assertEqual(self.ask(change+"network"),["changed"])
            c.close()
            self.assertEqual(c.mode(app.key,stamp),"network")
            self.assertFalse(service.spaces.choices(self.root))

    def test_system_browser_category_requires_exact_installed_command(self):
        launch="sample"
        app=dict(launcher=launch,argv=["/usr/bin/sample"],kinds=["WebBrowser"],file="/usr/share/applications/sample.desktop")
        check=lambda *args:service.browser_command(self.root,launch,args,app)
        self.assertTrue(check("/usr/bin/sample"))
        self.assertFalse(check("/usr/bin/true"))
        self.assertFalse(check("/usr/bin/chromium","--other"))
        app["file"]=str(self.root/"sample.desktop")
        self.assertFalse(check("/usr/bin/sample"))
        self.assertFalse(check(str(self.root/"firefox")))

    def test_legacy_shortcuts_open_only_fixed_views(self):
        c=self.controller
        dispatcher=self.root/".local/share/wslg-nvidia/desktop/bin/wslg-app"
        dispatcher.parent.mkdir(parents=True)
        dispatcher.touch(0o700)
        programs=self.root/".local/bin"
        programs.mkdir(parents=True)
        with patch.object(c,"look"),patch.object(c,"spawn") as spawn:
            for name,result in (("music","nativePlayer"),("settings","nativeSettings"),("taskman","nativeActivity"),
                                ("themes","nativeAppearance"),("updates","nativeUpdates")):
                launcher="wslg-"+name
                path=programs/launcher
                path.symlink_to(dispatcher)
                def shortcut(*args,identifier=launcher):
                    app=service.shared_apps.Shared(identifier,"Example",(str(path),*args),str(self.root))
                    c.shared={app.key:app}
                    c.next_launch=0
                    return self.ask("open "+app.key)
                self.assertEqual(shortcut(),[result])
                self.assertEqual(shortcut("--other"),["localLauncher"])
                self.assertEqual(shortcut(identifier="different"),["localLauncher"])
                self.assertEqual(shortcut(),[result])
                key=next(iter(c.shared))
                self.assertEqual(c.handle(("open "+key).encode(),iter([False,True]).__next__).splitlines()[0],"denied")
                c.grants.allowed[key]=(c.spec(key,c.shared[key])[1],"account")
                with patch.object(c,"launch",return_value="started") as launch:
                    self.assertEqual(shortcut(),["started"])
                    launch.assert_called_once()
                c.grants.allowed.clear()
                path.unlink()
                path.symlink_to("/usr/bin/true")
                self.assertEqual(shortcut(),["localLauncher"])
            spawn.assert_not_called()
            self.assertFalse(c.children or c.boxes or c.files)

    def test_legacy_web_uses_installed_chromium_and_tracks_actual_window(self):
        c=self.controller
        program=self.root/".local/bin/wslg-web"
        program.parent.mkdir(parents=True)
        program.symlink_to("/usr/bin/true")
        with patch.object(c,"look"),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            for suffix,flags,expected in (("",(),[]),("-private",("--private",),["--incognito"])):
                c.next_launch=0
                app=service.shared_apps.Shared("wslg-web"+suffix,"Web",(str(program),*flags),str(self.root))
                c.shared[app.key]=app
                child=spawn.return_value
                child.poll.return_value=None
                self.assertNotIn("window\t",c.status("refresh"))
                self.assertEqual(self.ask("open "+app.key),["started"])
                args,_,folder=spawn.call_args.args
                plan=json.loads((folder/"plan.json").read_text())
                self.assertEqual(plan["args"],["/usr/bin/chromium",*expected])
                self.assertTrue(plan["network"])
                key,name=front_service.Outside(Mock(),self.root).name(Mock(app="labwc",title=args[args.index("-t")+1]))
                self.assertEqual(name,"Chromium")
                self.assertIn("window\t"+key+"\t"+app.key,c.status("refresh").splitlines())
                child.poll.return_value=child.returncode=0
                self.assertTrue(c.reap())
                self.assertNotIn("window\t",c.status("refresh"))

    def test_pacific_browser_and_its_local_launcher_use_same_fallback_and_setting(self):
        c=self.controller
        item=dict(id="org.pacific.WebBrowser",name="Browser",argv=[str(self.root/".local/bin/pacific-browser")],folder="/")
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn") as spawn,patch.object(service,"stop"),patch.object(Path,"is_dir",return_value=True):
            self.assertEqual(self.ask("open browser"),["started"])
            first=json.loads((spawn.call_args.args[2]/"plan.json").read_text())
            self.assertEqual(first["args"],["/usr/bin/chromium"])
            self.assertTrue(first["network"])
            c.target("x-scheme-handler/https","https://example.invalid",interactive=True)
            link=json.loads((spawn.call_args.args[2]/"plan.json").read_text())
            self.assertEqual(link["store"],first["store"])
            self.assertTrue(link["network"])

    def test_same_named_launchers_and_several_documents(self):
        c=self.controller
        name="A"*60+"%o B"
        apps=[service.shared_apps.Shared("local."+word,name,("/usr/bin/true",),"/") for word in ("Read","View")]
        c.shared={app.key:app for app in apps}
        clients=[Mock() for _ in range(3)]
        for child in clients:child.poll.return_value=None
        with patch.object(c,"spawn",side_effect=clients) as spawn,patch.object(service,"stop"):
            for app in [*apps,apps[0]]:
                with patch.object(c,"catalogue",return_value=dict(id=app.launcher,name=name,argv=app.argv,folder="/")):
                    c.target("text/plain","sample")
            titles=[args[args.index("-t")+1] for (args,_,_),_ in spawn.call_args_list]
            self.assertNotIn("%o","".join(titles))
            self.assertEqual(titles[0],titles[2])
            self.assertNotEqual(titles[0],titles[1])
            def bindings():
                return [row for row in c.status("refresh").splitlines() if row.startswith("window\t")]
            expected=["window\t"+service.app_key(title)+"\t"+app.key for app,title in zip(apps,titles)]
            self.assertEqual(bindings(),expected)
            clients[0].poll.return_value=0
            c.reap()
            self.assertCountEqual(bindings(),expected)
            clients[2].poll.return_value=0
            c.reap()
            self.assertEqual(bindings(),expected[1:])
            c.close()
            self.assertFalse(bindings())

    def test_cancelled_launch_leaves_no_dock_binding(self):
        c=self.controller
        with patch.object(c,"spawn") as spawn,self.assertRaises(PermissionError):
            c.launch("mpv",lambda:True)
        spawn.assert_not_called()
        self.assertNotIn("window\t",c.status("refresh"))

    def test_browser_wrapper_uses_same_grant_as_dock_only_for_exact_command(self):
        c=self.controller
        item=dict(id="org.pacific.WebBrowser",name="Browser",argv=["/usr/bin/pacific-browser"],folder="/")
        _,stamp=c.spec("browser")
        c.grants.change("browser",stamp,stamp,"network")
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn"),patch.object(service,"stop"), \
                patch.object(Path,"is_dir",return_value=False),patch.object(service.os,"access",return_value=True), \
                patch.object(service.app_sandbox,"prepare",return_value=([],{})) as prepare:
            c.target("x-scheme-handler/https","https://example.invalid/",interactive=True)
            self.assertEqual(prepare.call_args.args[1],"browser")
            self.assertEqual(prepare.call_args.args[4],"network")
            item["argv"].append("--other")
            self.assertTrue(c.target("x-scheme-handler/https","https://example.invalid/",interactive=True).startswith("webPermission"))
            prepare.assert_called_once()

    def test_browser_profile_lease_across_launches(self):
        sandbox=service.app_sandbox
        first=sandbox.private(self.root,"browser")
        other=sandbox.private(self.root,"other")
        for program in sandbox.BROWSERS:
            plan=dict(args=[program,"https://example.invalid/"],network=True,store=first)
            with self.assertRaises(InterruptedError):
                with sandbox.browser_profile(plan) as active:
                    self.assertIs(active,plan)
                    for store,expected in [(first,None),(other,other),(None,None)]:
                        concurrent=dict(plan,store=store,network=False)
                        with sandbox.browser_profile(concurrent) as launched:
                            self.assertEqual(launched,dict(concurrent,store=expected))
                            self.assertEqual(concurrent["store"],store)
                    with sandbox.browser_profile(dict(plan,args=["/usr/bin/true"])) as unrelated:
                        self.assertEqual(unrelated["store"],first)
                    raise InterruptedError
            with sandbox.browser_profile(plan) as reopened:
                self.assertEqual(reopened["store"],first)

    def test_browser_renderers_can_nest_only_for_installed_programs(self):
        import json,socket
        c=self.controller
        url="https://example.invalid/test?q=1&more=2"
        for program in ("/usr/lib/firefox/firefox","/usr/bin/chromium","/usr/bin/pacific-browser","/usr/lib/pacific-browser/PacificBrowser","/usr/bin/code-oss","/usr/bin/claude-desktop","/usr/bin/true"):
            item=dict(id="chromium",name="Browser",argv=[program],folder=str(self.root))
            with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
                c.next_launch=0
                self.assertEqual(c.link(url),"refresh")
                outer,env,folder=spawn.call_args.args
                self.assertNotIn("WLR_NO_HARDWARE_CURSORS",env)
                self.assertIn("/usr/bin/swaybg",outer[outer.index("-s")+1])
                config=service.app_sandbox.ET.parse(folder/"rc.xml")
                rule=config.find('windowRules/windowRule[@type="normal"][@matchOnce="true"]')
                self.assertEqual(rule.find("action").get("name"),"Maximize")
                self.assertEqual(config.find("theme/maximizedDecoration").text,"none")
                plan=json.loads((folder/"plan.json").read_text())
                with socket.socket(socket.AF_UNIX) as sock:
                    sock.bind(str(folder/"wayland-0"))
                    cmd=service.app_sandbox.command(folder,plan,"wayland-0","")
                self.assertEqual(cmd[-1],url)
                self.assertIn("--unshare-all",cmd)
                self.assertEqual(cmd[cmd.index("PACIFIC_FRAMED")+1],"1")
                self.assertEqual(cmd[cmd.index("MOZ_GTK_TITLEBAR_DECORATION")+1],"none")
                self.assertEqual(cmd[cmd.index("GTK_CSD")+1],"0")
                self.assertIn("gtk-decoration-layout=:",Path(cmd[cmd.index("/etc/gtk-4.0/settings.ini")-1]).read_text())
                self.assertIn("--unshare-user",cmd)
                self.assertEqual("--share-net" in cmd,program in service.app_sandbox.BROWSERS)
                self.assertNotIn("--no-sandbox",cmd)
                self.assertEqual("--disable-userns" in cmd,program=="/usr/bin/true" or program in service.app_sandbox.FIREFOX)
                self.assertEqual("--disable-gpu" in cmd,program in ("/usr/bin/chromium","/usr/bin/code-oss","/usr/bin/claude-desktop"))
                self.assertEqual("--wait" in cmd,program=="/usr/bin/code-oss")
                self.assertEqual("PACIFICWEB_SWITCHES" in cmd,"pacific-browser" in program)

    def test_a_browser_has_its_own_windows_only_with_a_server_that_seals_them(self):
        c=self.controller
        sandbox=service.app_sandbox
        item=dict(id="chromium",name="Chromium",argv=["/usr/bin/chromium"],folder=str(self.root))
        def launch(argv="/usr/bin/chromium",**env):
            item["argv"]=[argv];c.next_launch=0
            with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn",side_effect=lambda *a:Mock()) as spawn,patch.object(service,"stop"), \
                    patch.dict(os.environ,WAYLAND_DISPLAY="wayland-1",**env):
                c.target("x-scheme-handler/https","https://example.invalid/")
            command,outer,folder=spawn.call_args.args
            return command,outer,folder,json.loads((folder/"plan.json").read_text()),list(c.boxes.values())[-1][1]
        # An unpatched or an older server, or one of another seat: the private compositor.
        for env in ({},{"PACIFIC_SEALED":""},{"PACIFIC_SEALED":"wayland-0"}):
            command,outer,_,plan,called=launch(**env)
            self.assertEqual(command[0],str(service.HERE/"windowserver/labwc"))
            self.assertNotIn("window",plan)
            self.assertEqual(outer["PACIFIC_APP_COPY_OUT"],"1")
            self.assertTrue(called.startswith("Nautica · "))
        command,outer,folder,plan,called=launch(PACIFIC_SEALED="wayland-1")
        self.assertEqual(command[-1],str(service.HERE/"host/apps/app_sandbox.napp"))
        self.assertEqual((called,plan["window"]),("chromium",["chromium","copy-out-"+folder.name]))
        self.assertNotIn("PACIFIC_APP_CLIPBOARD",outer)
        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(folder/"wayland"))
            inner=sandbox.command(folder,plan,"wayland","")
        self.assertIn(str(folder/"wayland"),inner)
        self.assertNotIn("DISPLAY",inner)
        for word in ("--dev-bind","--dev-bind-try","/dev/dri","PULSE_SERVER"):self.assertNotIn(word,inner)
        self.assertIn("close,minimize,maximize:",(folder/"defaults").read_text())
        # Any other program keeps the private compositor.
        self.assertNotIn("window",launch("/usr/bin/true",PACIFIC_SEALED="wayland-1")[3])
        plan=json.loads(Path(sandbox.prepare(self.root,"x","X",("/usr/bin/chromium",),"network",self.root,"wayland-1",clipboard=True,window="chromium")
                             and self.root/"plan.json").read_text())
        self.assertEqual(plan["window"],["chromium","clipboard-"+self.root.name])

    def test_trust_build_survives_login_and_rechecks_links_updates_and_revocation(self):
        c=self.controller
        root=self.root/"Applications/Tern.app"
        program=root/"Contents/Linux/Tern"
        program.parent.mkdir(parents=True)
        program.write_text("#!/bin/sh\n")
        program.chmod(0o755)
        app=service.shared_apps.Shared("local.app.Tern","Tern",("/usr/bin/pacific","open",str(root)),str(self.root))
        c.shared={app.key:app}
        item=dict(id=app.launcher,name=app.name,argv=app.argv,folder=app.folder)
        args,stamp=c.spec(app.key,app)
        access=f"access {app.key}\t{stamp}\t"
        url="https://example.invalid/"
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"look"),patch.object(c,"publish"),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            spawn.side_effect=lambda *a:Mock(poll=Mock(return_value=None))
            self.assertEqual(self.ask(f"access mpv\t{c.spec('mpv')[1]}\tbuild"),["denied"])
            self.assertEqual(self.ask(access+"build"),["changed"])
            c.grants=service.app_sandbox.Grants()
            self.assertIn(f"access\t{app.key}\tbuild\t{stamp}",c.status("refresh").splitlines())
            self.assertEqual(c.mode(app.key,stamp),"account")
            self.assertEqual(c.launch(app.key,lambda:False),"started")
            self.assertEqual(spawn.call_args.args[0][-3:],list(args))
            c.target("x-scheme-handler/https",url)
            self.assertEqual(spawn.call_args.args[0][-4:],[*args,url])
            library=root/"Contents/engine.so"
            library.write_text("new")
            self.assertEqual(c.mode(app.key,stamp),"isolated")
            c.target("x-scheme-handler/https",url)
            plan=json.loads((spawn.call_args.args[2]/"plan.json").read_text())
            self.assertFalse(plan["network"])
            library.unlink()
            library.symlink_to(program)
            self.assertEqual(self.ask(access+"build"),["denied"])
            self.assertEqual(c.mode(app.key,stamp),"isolated")
            library.unlink()
            self.assertEqual(self.ask(access+"isolated"),["changed"])
            self.assertEqual(c.mode(app.key,stamp),"isolated")
            self.assertEqual(self.ask(access+"build"),["changed"])
            self.assertEqual(self.ask(f"revoke {app.key}\t{stamp}"),["revoked"])
            self.assertEqual(c.mode(app.key,stamp),"isolated")

    def test_changed_browser_bundle_loses_pages_and_network(self):
        c=self.controller
        app=self.root/"Applications/Web.app"
        program=app/"Contents/Linux/Web"
        program.parent.mkdir(parents=True)
        program.write_text("#!/bin/sh\n")
        program.chmod(0o755)
        shared=service.shared_apps.Shared("local.app.Web","Web",("/usr/bin/pacific","open",str(app)),str(self.root))
        c.shared={shared.key:shared}
        item=dict(id=shared.launcher,name="Web",argv=shared.argv,folder=str(self.root))
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"look"),patch.object(c,"publish"),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            spawn.side_effect=lambda *args: Mock()  # each launch owns a distinct child and temporary directory
            def link():
                c.next_launch=0
                c.target("x-scheme-handler/https","https://example.invalid")
                return json.loads((spawn.call_args.args[2]/"plan.json").read_text())
            plan=link()
            self.assertEqual((plan["network"],plan.get("pages")),(False,None))
            _,stamp=c.spec(shared.key,shared)
            for field,value in (("network","network"),("pages","on")):
                self.assertEqual(self.ask(f"permit {shared.key}\t{stamp}\t{field}\t{value}\talways"),["changed"])
            plan=link()
            self.assertEqual((plan["network"],plan["pages"]),(True,True))
            self.assertEqual(plan["args"],["/application/Contents/Linux/Web","https://example.invalid"])
            self.assertIn("pages\t"+shared.key+"\t1",c.status("refresh").splitlines())
            (app/"Contents/engine.so").write_text("swapped")
            plan=link()
            self.assertEqual((plan["network"],plan.get("pages")),(False,None))

    def test_page_approval_survives_identical_reinstall_and_another_edit(self):
        c=self.controller
        bundle=self.root/"Applications/Web.app"
        program=bundle/"Contents/Linux/Web"
        program.parent.mkdir(parents=True)
        program.write_bytes(b"browser")
        app=service.shared_apps.Shared("local.app.Web","Web",("/usr/bin/pacific","open",str(bundle)),str(self.root))
        c.shared={app.key:app}
        def stamp():return c.spec(app.key,app)[1]
        def permit(field,value):
            self.assertEqual(self.ask(f"permit {app.key}\t{stamp()}\t{field}\t{value}\talways"),["changed"])
        def check(mode,pages):
            c.close()
            rows=c.status("refresh").splitlines()
            self.assertIn(f"access\t{app.key}\t{mode}\t{stamp()}",rows)
            self.assertIn(f"pages\t{app.key}\t{pages}",rows)
        with patch.object(c,"look"),patch.object(c,"publish"):
            permit("network","internet")
            permit("pages","on")
            old=stamp()
            program.unlink()
            program.write_bytes(b"browser")
            self.assertNotEqual(stamp(),old)
            check("internet","1")
            permit("clipboard","off")
            check("internet","1")
            program.write_bytes(b"new browser")
            permit("gpu","off")
            check("isolated","0")
            self.assertIn(f"pageReview\t{app.key}\tinternet",c.status("refresh").splitlines())
            permit("network","network")
            check("isolated","0")
            permit("pages","on")
            check("network","1")
            permit("pages","off")
            check("network","0")
            self.assertNotIn("pageReview",c.status("refresh"))

    def test_file_uses_actual_handler_and_one_readonly_selection(self):
        import json
        c=self.controller
        item=dict(id="sample",name="Sample",argv=["/usr/bin/true"],folder=str(self.root))
        path=self.root/"drawing.svg"
        path.write_text('<svg viewBox="0 0 5 5"><rect width="5" height="5"/></svg>')
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            c.target("image/svg+xml",path)
            command,env,folder=spawn.call_args.args
            self.assertEqual(command[0],str(service.HERE/"windowserver/labwc"))
            self.assertNotIn("PACIFIC_APP_CLIPBOARD",env)
            plan=json.loads((folder/"plan.json").read_text())
            self.assertEqual(plan["args"],["/usr/bin/true","/selected/Drawing.png"])
            self.assertTrue(Path(plan["selection"][0]).read_bytes().startswith(b"\x89PNG"))
            self.assertNotIn(str(path),str(plan))
            path.write_text("<svg><script/></svg>")
            with self.assertRaises(ValueError):c.target("image/svg+xml",path)
            spawn.assert_called_once()

    def test_html_legacy_web_and_selection_isolation(self):
        import json,socket
        c=self.controller
        program=self.root/".local/bin/wslg-web"
        program.parent.mkdir(parents=True)
        program.symlink_to("/usr/bin/true")
        item=dict(id="wslg-web",name="Web",argv=[str(program)],folder=str(self.root))
        page=self.root/".local/share/pacific-native/Documents/Local #1.HTML"
        page.parent.mkdir(parents=True)
        page.write_text("<!DOCTYPE html><svg><text>One</text></svg>")
        with patch.object(c,"catalogue",return_value=item),patch.object(c,"spawn") as spawn,patch.object(service,"stop"):
            c.target("text/html",c.find("Documents/"+page.name))
            folder=spawn.call_args.args[2]
            plan=json.loads((folder/"plan.json").read_text())
            self.assertEqual(plan["args"],["/usr/bin/chromium","/home/app/Selected/"+page.name])
            self.assertIsNone(plan["store"])
            self.assertFalse(plan["network"])
            with socket.socket(socket.AF_UNIX) as sock:
                sock.bind(str(folder/"wayland-0"))
                cmd=service.app_sandbox.command(folder,plan,"wayland-0","")
                fd=int(cmd[cmd.index("--ro-bind-fd")+1])
                self.addCleanup(os.close,fd)
                self.assertEqual(cmd[cmd.index("/home/app")-1],"--tmpfs")
                self.assertEqual(os.fstat(fd).st_ino,page.stat().st_ino)
                self.assertEqual(cmd[cmd.index("--ro-bind-fd")+2],cmd[-1])
                self.assertNotIn(str(page.parent),cmd)
                page.rename(page.with_suffix(".bak"))
                page.touch()
                with self.assertRaises(PermissionError):service.app_sandbox.command(folder,plan,"wayland-0","")

    def test_user_bundle_without_access_to_other_apps(self):
        bundle=self.root/"Applications/Example.app"
        program=bundle/"Contents/MacOS/Manager"
        program.parent.mkdir(parents=True)
        program.touch(mode=0o700)
        args,visible=service.app_sandbox.application(self.root,("/usr/bin/pacific","open",str(bundle)),self.root)
        self.assertEqual(visible,str(bundle))
        self.assertEqual(args,["/application/Contents/MacOS/Manager"])

    def test_login_browser_uses_the_filtered_finder_connection(self):
        with patch.dict(os.environ,PACIFIC_NATIVE_SEAT="1"):
            args, env = service.command("browser","/usr/bin/browser",self.root,self.root)
        self.assertIn("DBUS_SESSION_BUS_ADDRESS=unix:path="+str(self.root/"panel-bus"),args)
        self.assertIn("GTK_USE_PORTAL=1",args)
        self.assertIn("GTK_CSD=0",args)
        self.assertIn("PACIFIC_FRAMED=1",args)
        self.assertIn("PACIFIC_NATIVE_PANEL=1",args)
        self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",env)

    def test_no_ambient_authority(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            for bad in ("open steam -silent","open /usr/bin/steam","open foot","open dbus","open mpv;id","open python","open sshd",
                        "open networkmanager","allow steam","confirm steam fake","open steam\n","autostart steam","open ../steam",
                        "open mpv file","open","steam","open shared-0000000000000000"):
                self.assertEqual(self.ask(bad)[0],"denied",bad)
            for key in service.PROFILES:
                with self.assertRaises(PermissionError):
                    resolve("portal "+key)
            with patch.dict(os.environ,PACIFIC_TEST="1"):
                self.assertEqual(self.ask("open steam")[0],"denied")
            spawn.assert_not_called()

    def test_only_fixed_commands_and_a_private_x_server(self):
        self.trust("steam")
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("open steam")[0],"started")
            args = spawn.call_args.args[0]
            self.assertEqual(args[1:5],["-I",str(service.HERE/"naut.py"), str(service.HERE/"host/apps/x11_app.napp"),str(service.HERE/"labwc")])
            self.assertEqual(args[-2:],["--","/usr/bin/steam"])
            self.assertNotIn("shell",spawn.call_args.kwargs)
            env = spawn.call_args.kwargs["env"]
            self.assertFalse(set(env)&{"LD_PRELOAD","DISPLAY","DBUS_SESSION_BUS_ADDRESS","WAYLAND_SOCKET"})
            self.assertEqual(env["WLR_XWAYLAND"],"/usr/bin/Xwayland")
            self.assertNotEqual(env["XDG_RUNTIME_DIR"],str(self.root))
            spawn.return_value.terminate.assert_not_called()
            spawn.return_value.poll.return_value=0
            spawn.assert_called_once()

    def test_running_apps_and_the_second_try(self):
        self.trust("mpv")
        with patch.object(service.subprocess,"Popen") as spawn, patch.object(service,"raise_window") as front, patch.object(service,"stop"):
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("show mpv")[0],"refresh")
            front.assert_not_called()
            self.assertEqual(self.ask("open mpv")[0],"started")
            rows={r.split("\t")[0]:r.split("\t") for r in self.controller.handle(b"show mpv",lambda:False).splitlines()[1:]}
            self.assertEqual((rows["mpv"][4],rows["blender"][4]),("1","0"))
            self.assertEqual((rows["hybrid-disks"][5],rows["mpv"][5]),("1","0"))
            self.assertIn("mpv",front.call_args.args[0])
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            # It fails at once: once more, now with X11 around it. A second failure ends it.
            spawn.return_value.poll.return_value=spawn.return_value.returncode=1
            self.assertIsNone(self.controller.handle(b"timeout",lambda:False))
            self.assertEqual(spawn.call_count,2)
            self.assertIn(str(service.HERE/"host/apps/x11_app.napp"),spawn.call_args.args[0])
            self.assertTrue(self.controller.handle(b"timeout",lambda:False).startswith("refresh"))
            self.assertEqual((spawn.call_count,self.controller.children),(2,{}))

    def test_only_steam_fills_the_screen(self):
        env = service.command("steam","/usr/bin/steam",self.root,self.root)[1]
        with patch.object(service.threading,"Thread") as thread, patch.object(service.subprocess,"run") as run:
            self.assertFalse(self.fill_screen(service.PROFILES["mpv"],env))
            with patch.dict(os.environ,PACIFIC_NATIVE_SEAT="1"):
                self.assertFalse(self.fill_screen(service.PROFILES["steam"],env))
            thread.assert_not_called()
            self.assertTrue(self.fill_screen(service.PROFILES["steam"],env))
            thread.call_args.kwargs["target"]()
            self.assertEqual(run.call_args.args[0][-1],"Pacific Exception · Steam")
            self.assertFalse(set(run.call_args.kwargs["env"])&{"LD_PRELOAD","DISPLAY","DBUS_SESSION_BUS_ADDRESS"})
        with patch("host.core.registry.trusted",side_effect=PermissionError):
            self.assertFalse(self.fill_screen(service.PROFILES["steam"],env))

    def test_citrix_runs_from_a_private_copy(self):
        binary=self.root/"Applications"/service.PROFILES["citrix"].program
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"first")
        binary.chmod(0o700)
        row=next(line.split("\t") for line in self.controller.handle(b"list",lambda:False).splitlines() if line.startswith("citrix\t"))
        self.assertEqual(row[1:4],["Citrix Desk","yes","Swift"])
        self.assertIn("workspace",row[7].split())
        with patch.object(service.subprocess,"Popen") as spawn, patch.object(service,"stop"):
            spawn.return_value.poll.return_value=None
            self.assertEqual(self.ask("open citrix")[0],"started")
            copy=Path(self.controller.children["citrix"][1].name)/service.PROFILES["citrix"].program
            self.assertEqual((copy.read_bytes(),copy.stat().st_mode&0o777),(b"first",0o700))
            self.controller.close()
            self.controller.next_launch=0
            spawn.reset_mock()
            # Not with a file that points elsewhere, and not one that others may change.
            link=binary.with_name("link")
            link.symlink_to(binary)
            self.assertEqual(self.ask("open citrix")[0],"denied")
            link.unlink()
            binary.chmod(0o777)
            self.assertEqual(self.ask("open citrix")[0],"denied")
            spawn.assert_not_called()

    def test_pacific_apps_keep_fixed_arguments(self):
        with patch.object(service.subprocess,"Popen") as spawn:
            spawn.return_value.poll.return_value=None
            for key in ("hybrid-disks","hybrid-keychain"):
                self.trust(key)
                self.controller.next_launch=0
                self.assertEqual(self.ask("open "+key)[0],"started")
            # They open directly: no window server, and so no black window, around them.
            self.assertFalse(any("labwc" in word for call in spawn.call_args_list for word in call.args[0]))
            photo,keys=(" ".join(call.args[0]) for call in spawn.call_args_list)
            self.assertTrue(photo.endswith(" -I /usr/lib/pacific-shell/run.py disks"))
            self.assertIn("--config-file=",photo)
            self.assertTrue(keys.endswith(" -I /usr/lib/pacific-shell/run.py keychain"))
            self.assertIn(f"/run/user/{os.getuid()}/bus",keys)
            for call in spawn.call_args_list:
                self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",call.kwargs["env"])
                self.assertEqual(call.kwargs["env"]["WAYLAND_DISPLAY"],"/private/wayland")
        self.assertEqual([k for k,p in service.PROFILES.items() if p.bus],["hybrid-imagecapture","hybrid-keychain"])

    def test_files_open_only_from_natives_folders_and_never_run(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ,{"XDG_RUNTIME_DIR":home,"PACIFIC_TEST":"0"}):
            root=Path(home).resolve()/".local/share/pacific-native/Documents";root.mkdir(parents=True)
            (root/"My note.pdf").write_bytes(b"%PDF");(root/"a.zip").write_bytes(b"PK\x05\x06"+bytes(18));(root/"a.xyzzy").write_bytes(b"\0\1");(root/"run.sh").write_text("#!/bin/sh\n");(root/"a.py").write_text("x");(root/"a.exe").write_bytes(b"MZ\0\0");(root/"a.desktop").write_text("[Desktop Entry]\nType=Application\n");(root/"link.pdf").symlink_to(root/"a.zip");(Path(home)/"out.pdf").write_bytes(b"%PDF")
            c=service.Controller();c.home=Path(home).resolve()
            with patch.object(service,"display",return_value="wayland-9"),patch.object(c,"target") as spawn:
                for name in ("Documents","Documents/link.pdf","../../../out.pdf","/etc/x.pdf","Documents/none.pdf"):
                    c.next_launch=0;self.assertTrue(c.handle(("file "+name).encode(),lambda:False).startswith("unopened"),name)
                real,handler=service.subprocess.run,{}
                def run(args,**options):
                    if args[1]!="mime":
                        return real(args,**options)
                    app=handler.get(args[2])
                    return service.subprocess.CompletedProcess(args,0,f"Default application for “{args[2]}”: {app}\n" if app else f"No default applications for “{args[2]}”\n")
                with patch.object(service.subprocess,"run",side_effect=run),patch.object(c,"handlers",return_value=[]):
                    def ask(name):
                        c.next_launch=0;return c.handle(("file Documents/"+name).encode(),lambda:False).split("\n")[0].split("\t")[0]
                    for name in ("run.sh","a.py","a.exe","a.desktop"):
                        self.assertEqual(ask(name),"program",name)
                    self.assertEqual((ask("a.zip"),ask("a.xyzzy")),("unknown","unknown"))
                    handler["application/zip"]="local.pacific.RunScript.desktop"
                    self.assertEqual(ask("a.zip"),"program")
                    spawn.assert_not_called()
                    handler.update({"application/zip":"zip.desktop","application/pdf":"pdf.desktop"})
                    for name in ("a.zip","My note.pdf"):
                        self.assertEqual(ask(name),"fallback")
                        self.assertEqual(spawn.call_args.args,("application/zip" if name=="a.zip" else "application/pdf",root/name))

    def test_hybrids_files_open_only_while_shared(self):
        from host.files import variants_service
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ,{"XDG_RUNTIME_DIR":home,"PACIFIC_TEST":"0"}):
            home=Path(home).resolve();docs=home/"Documents";docs.mkdir();(home/"Secret").mkdir()
            for f in (docs/"a b.pdf",docs/".hidden.pdf",docs/"twice.pdf",home/"Secret/x.pdf"):
                f.write_bytes(b"%PDF")
            (docs/"link.pdf").symlink_to(docs/"a b.pdf");os.link(docs/"twice.pdf",home/"Secret/twice.pdf")
            other=variants_service.Controller(home,True)
            (home/"place").mkdir();other.open(home/"place")
            c=service.Controller(other);c.home=home
            with patch.object(c,"target") as spawn,patch.object(c,"openers",return_value=[{"id":"v.desktop","file":"/usr/share/applications/v.desktop"}]) as openers:
                def ask(packet):
                    c.next_launch=0;return c.handle(packet.encode(),lambda:False).split("\n")[0]
                good="with v.desktop\tPacific-Hybrid/Documents/a b.pdf"
                self.assertEqual(ask(good),"unopened")          # sharing is off until Native says otherwise
                other.allow("read")
                for name in ("Documents/link.pdf","Documents/.hidden.pdf","Documents/twice.pdf","Secret/x.pdf","../x.pdf","Documents/../Secret/x.pdf","Documents",""):
                    self.assertEqual(ask("with v.desktop\tPacific-Hybrid/"+name),"unopened",name)
                self.assertEqual(ask("with other.desktop\tPacific-Hybrid/Documents/a b.pdf"),"unopened")
                self.assertEqual(ask("with v.desktop"),"unopened")
                spawn.assert_not_called()
                self.assertEqual(ask(good),"refresh")
                self.assertEqual(spawn.call_args.args,("/usr/share/applications/v.desktop",docs/"a b.pdf"))
                self.assertNotIn((("Pacific-Hybrid/Documents/a b.pdf","v.desktop"),),openers.call_args_list)
                self.assertEqual(ask(good.replace("with","always",1)),"refresh")
                openers.assert_called_with("Pacific-Hybrid/Documents/a b.pdf","v.desktop")
                with patch.dict(os.environ,PACIFIC_TEST="1"):
                    self.assertEqual(ask(good),"unopened")
                other.allow("off")
                self.assertEqual(ask(good),"unopened")

    def test_no_openers_for_programs(self):
        import json
        app=lambda i:{"id":i,"name":i.title(),"file":"/x/"+i,"usual":i=="a.desktop"}
        with patch.object(self.controller,"find",return_value=Path("/x")):
            for kind,shown in (("application/pdf",["opener\ta.desktop\tA.Desktop\t1"]),("text/x-python",[]),("application/x-shellscript",[])):
                answer=json.dumps({"kind":kind,"apps":[app("a.desktop"),app("wine.desktop")]})
                with patch.object(service,"output",return_value=answer.encode()):
                    rows=self.controller.handle(b"apps Documents/x",lambda:False).splitlines()
                self.assertEqual(rows[0],"openers");self.assertEqual([r for r in rows if r.startswith("opener\t")],shown)
        self.assertEqual(self.ask("apps Documents/none"),["openers"])       # a menu gets an empty list, not a complaint

    def test_a_choice_is_kept_for_both_desktops(self):
        import json, subprocess
        from host.apps import shared_apps
        apps=self.root/".local/share/applications";apps.mkdir(parents=True);(self.root/".config").mkdir()
        for n in "ab":
            (apps/(n+".desktop")).write_text(f"[Desktop Entry]\nType=Application\nName={n}\nExec=/usr/bin/true %f\nMimeType=application/pdf;\n")
        (apps/"mimeinfo.cache").write_text("[MIME Cache]\napplication/pdf=a.desktop;b.desktop;\n")
        own=self.root/".config/pacific-mimeapps.list";own.write_text("# mine\n[Default Applications]\ntext/plain=t.desktop\n")
        pdf=self.root/"x.pdf";pdf.write_bytes(b"%PDF-1.4\n")
        env=dict(HOME=str(self.root),PATH="/usr/bin",XDG_DATA_DIRS=str(self.root/"data"),XDG_CURRENT_DESKTOP=shared_apps.DESKTOP)
        (self.root/"data").mkdir();(self.root/"data/mime").symlink_to("/usr/share/mime")
        def ask(*more):
            return subprocess.run([sys.executable,"-I","-B",str(service.HERE/"naut.py"),shared_apps.__file__,"openers",str(pdf),*more],env=env,capture_output=True)
        self.assertNotEqual(ask("t.desktop").returncode,0)
        self.assertNotIn("application/pdf",own.read_text())
        done=ask("b.desktop");self.assertEqual(done.returncode,0,done.stderr)
        self.assertEqual([(a["id"],a["usual"]) for a in json.loads(ask().stdout)["apps"]],[("b.desktop",True),("a.desktop",False)])
        for line in ("# mine","text/plain=t.desktop","application/pdf=b.desktop"):
            self.assertIn(line,own.read_text())

    def test_mail_names_only_files_and_never_an_address(self):
        docs=self.root/".local/share/pacific-native/Documents";docs.mkdir(parents=True);(docs/"--to=x").write_text("x");(docs/"Trip").mkdir()
        (docs/"link").symlink_to("/etc/passwd")
        self.assertEqual(self.ask("mail Documents/Trip")[0],"unmailed")        # no tool
        self.assertNotIn("mailer\tyes",self.controller.status("refresh"))
        tool=self.root/"Tools/mailme";tool.parent.mkdir()
        tool.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\" > "+str(self.root/"said")+"\nread x && exit 9\necho \"mailme: Not set up yet.\" >&2\nexit $(cat "+str(self.root/"code")+")\n")
        tool.chmod(0o775);self.assertIsNone(self.controller.mailer())          # others could change it
        tool.chmod(0o755);self.assertIn("mailer\tyes",self.controller.status("refresh"))
        for bad in ("mail Documents/link","mail Documents/../../x","mail /etc/passwd","mail Documents/Trip\tDocuments/none","mail Pacific-Hybrid/Documents/x"):
            self.assertEqual(self.ask(bad)[0],"unmailed",bad)
        for code,answer in (("0",["mailed"]),("1",["unmailed","Not set up yet."])):
            (self.root/"code").write_text(code)
            self.assertEqual(self.ask("mail Documents/--to=x\tDocuments/Trip"),["mailing"])
            self.assertEqual(self.controller.timeout(),2)
            self.assertEqual(self.ask("mail Documents/Trip")[0],"unmailed")    # one at a time
            self.controller.mailing.wait(5)
            self.assertEqual(self.ask("timeout"),answer)
            self.assertEqual((self.root/"said").read_text().split("\n")[:3],["--",str(docs/"--to=x"),str(docs/"Trip")])
        with patch.dict(os.environ,PACIFIC_TEST="1"):
            self.assertEqual(self.ask("mail Documents/Trip")[0],"unmailed")

    def test_missing_module_is_unavailable(self):
        def absent(path,program=True):
            if str(path).endswith("imagecapture.py"):
                raise FileNotFoundError
            return str(path)
        with patch.object(service,"trusted",side_effect=absent):
            rows=self.controller.handle(b"list",lambda:False).splitlines()[1:]
        states={row.split("\t")[0]:row.split("\t")[2:] for row in rows}
        self.assertEqual(states["hybrid-imagecapture"][:2],["missing","Pacific"])
        self.assertEqual(states["hybrid-photos"][:2],["yes","Pacific"])
