"""Test an in-place upgrade, policy decisions, revocation and the real PTY in temporary homes."""
import ctypes
import json
import mmap
import os
from pathlib import Path
from PIL import ImageFont
import pwd
import plistlib
import resource
import runpy
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch

base = Path(__file__).resolve().parents[1]
dist = base/"Dist"
fix = runpy.run_path(str(dist/"app-access.py"))
payload = fix["sources"]()
catalog = plistlib.loads(payload[fix["THEME_CATALOG"]])
widgets = next(row for row in catalog["appearance"] if row["key"] == "widgetTheme")
assert widgets["value"] == "Standard" and "Ink" in widgets["options"]
lib = fix["LIB"]
home = Path(pwd.getpwuid(os.getuid()).pw_dir)
with TemporaryDirectory(prefix="nautica-upgrade-") as tmp:
    folder = Path(tmp)
    system = fix["SYSTEM"]
    if system.is_dir():
        clone = folder/"login"
        for name in payload:
            target = clone/lib/name
            target.parent.mkdir(parents=True, exist_ok=True)
            if (system/lib/name).is_file():
                shutil.copy(system/lib/name, target)
        before = fix["changes"](clone,payload,system=True,staging=True)
        fix["apply"](before)
        assert not fix["changes"](clone,payload,system=True,staging=True)
        assert (clone/lib/"host/apps/shared_apps.napp").read_bytes().startswith(b"#!/opt/nautica-linux-2.0/")
        assert os.access(clone/lib/"PacificNative",os.X_OK)
        print("Login repair and repeat verification passed in temporary storage.")
    account = folder/"account"
    account.mkdir(mode=0o700)
    stage = account/".local/opt/nautica-linux-2.0"
    original = home/".local/opt/nautica-linux-2.0"
    if not original.is_dir():
        original = fix["SYSTEM"]
    assert original.is_dir(), "Run against a host with the pinned windowed or system edition."
    shutil.copytree(original, stage, symlinks=True)
    renderer = stage/lib/"PacificNative"
    installed = renderer.read_bytes()
    renderer.write_bytes(installed+b"local change")
    try:
        fix["changes"](stage,payload)
        raise AssertionError("Accepted an edited renderer")
    except RuntimeError as exc:
        assert "Preserving" in str(exc)
    renderer.write_bytes(installed)
    # Rehearse an upgrade even when the host already has both private faces.
    for name in fix["MONO"]:
        (stage/lib/name).unlink(missing_ok=True)
    edited = stage/lib/"share/JetBrainsMono-Regular.otf"
    edited.write_bytes(b"local replacement")
    try:
        fix["changes"](stage,payload)
        raise AssertionError("Accepted a modified font")
    except RuntimeError as exc:
        assert "Preserving" in str(exc)
    edited.unlink()
    if original == fix["SYSTEM"]:
        p = stage/lib/"host/apps/shared_apps.napp"
        p.write_text(p.read_text().replace("#!/opt/nautica-linux-2.0/usr/lib/","#!/usr/lib/",1))
    for name in ("host/apps/terminal_service.napp", "host/ai/assistant_service.nai", fix["THEME_CATALOG"]):
        changed = stage/lib/name
        before = changed.read_bytes()
        changed.write_bytes(before + b"\n# preserve local edits\n")
        try:
            fix["changes"](stage,payload)
            raise AssertionError("Overwrote an unrelated edit")
        except RuntimeError as exc:
            assert "Preserving" in str(exc)
        changed.write_bytes(before)
    updates = fix["changes"](stage,payload)
    if len(updates) > 1:
        publish = fix["write"]
        def fail_second(path,data,mode):
            if path == list(updates)[1]:
                raise OSError("simulated write error")
            publish(path,data,mode)
        with patch.dict(fix["apply"].__globals__,write=fail_second):
            try:
                fix["apply"](updates)
                raise AssertionError("Expected interruption")
            except OSError:
                pass
        assert fix["changes"](stage,payload) == updates
    fix["apply"](updates)
    assert not fix["changes"](stage,payload)
    for style in ("Regular", "Bold"):
        path = stage/lib/f"share/JetBrainsMono-{style}.otf"
        for size in range(9, 29):
            face = ImageFont.truetype(str(path), size, layout_engine=ImageFont.Layout.BASIC)
            assert face.getname() == ("JetBrains Mono", style)
            widths = {face.getlength(chr(c)) for c in range(32, 127)}
            assert widths == {(size*6+5)//10}, (style, size, widths)
    print("Terminal font repair, local edit protection and regular/bold grid widths passed at 9–28 px.")
    print("Upgrade, changed-file protection, rollback and repeat check passed.")
    sys.path.insert(0,str(stage/lib))
    import naut
    from host.apps import app_service, fedora_access as fed, terminal_service, app_permissions
    from host.core.safety import no_dumps
    from host.ai import assistant_service
    no_dumps()
    libc = ctypes.CDLL(None)
    assert libc.prctl(66,0,0,0,0) & 1 and libc.prctl(3,0,0,0,0)==0
    assert resource.getrlimit(resource.RLIMIT_CORE) == (0,0)
    try:
        with mmap.mmap(-1,4096,flags=mmap.MAP_PRIVATE|mmap.MAP_ANONYMOUS,
                       prot=mmap.PROT_READ|mmap.PROT_WRITE|mmap.PROT_EXEC):
            raise AssertionError("Broker accepted writable executable pages")
    except PermissionError:
        pass
    assert subprocess.check_output([sys.executable,"-IB","-c","import ctypes; print(ctypes.CDLL(None).prctl(66,0,0,0,0))"]).strip()==b"0"
    print("Broker rejects writable executable memory. Forked JIT runtimes are independent.")
    h = account/fed.PRIVATE
    h.mkdir(parents=True)
    os.environ.update(HOME=str(h),XDG_RUNTIME_DIR=tmp,WAYLAND_DISPLAY="fixture",XDG_CONFIG_HOME=str(h/".config"),
                      XDG_DATA_HOME=str(h/".local/share"),XDG_CACHE_HOME=str(h/".cache"))
    app_service.display=lambda: str(folder/"fixture")
    tools=account/".local/bin"
    tools.mkdir(parents=True)
    for tool in ("codex","claude"):
        (tools/tool).write_text('#!/usr/bin/bash\nprintf "%s" "$HOME" > "$HOME/'+tool+'-result"\n')
        (tools/tool).chmod(0o700)
    claude=account/".local/lib/claude-desktop/claude-desktop"
    claude.parent.mkdir(parents=True)
    shutil.copy("/usr/bin/true",claude)
    (tools/"claude-desktop").symlink_to(claude)
    with patch("pwd.getpwuid",return_value=SimpleNamespace(pw_dir=str(account),pw_name="tester")):
        opts=fix["preference"]
        opts(account,"access-off")
        assert opts(account,"repair")==fix["OFF"] and not fed.account(h)
        assert terminal_service.account_env(h)["HOME"]==str(h)
        opts(account,"access")
        assert fed.account(h) == account and fed.account(account) is None
        with patch.dict(os.environ,PACIFIC_SAFE_MODE="software"):
            assert not fed.account(h)
        with patch.dict(os.environ,PACIFIC_TEST="1"):
            assert not fed.account(h)
        c=app_service.Controller()
        c.open(folder)
        c.look()
        def policy(item):
            args,stamp=c.spec(item.key,item)
            return c.policy(item.key,stamp,args,item.launcher)
        candidates={a.launcher:a for a in c.shared.values() if policy(a).mode=="account"}
        skipped = [a.launcher for a in c.shared.values() if a.launcher not in candidates]
        print("Non-account launchers", skipped)
        assert "org.gnome.Calculator" in candidates
        assert not [name for name in skipped if c.spaces.get(name,{}).get("file","").startswith("/usr/share/applications/")]
        for exe in ("/usr/bin/wine", "/usr/bin/wine64", "/usr/bin/proton", "/tmp/App.EXE", "/tmp/Setup.msi"):
            assert fed.windows("test", (exe,))
        for flag in ({"PACIFIC_SAFE_MODE":"gpu"}, {"PACIFIC_TEST":"1"}):
            with patch.dict(os.environ,**flag):
                assert not any(policy(a).account_home for a in c.shared.values())
        opts(account,"access-off")
        assert not any(policy(a).account_home for a in c.shared.values())
        opts(account,"access")
        assert {"org.mozilla.firefox",fed.CLAUDE,"foot"} <= set(candidates),candidates
        print("Verified account grants",len(candidates))
        for item in candidates.values():
            assert policy(item).account_home==account
        item=candidates["org.mozilla.firefox"]
        entry=c.spaces[item.launcher]
        args,stamp=c.spec(item.key,item)
        assert c.policy(item.key,stamp,args,item.launcher,opening=True,source=entry["file"]).account_home==account
        assert c.policy(item.key,stamp,args,item.launcher,opening=True,source="/tmp/local.desktop").mode!="account"
        assert c.policy(item.key,stamp,(*args,"--other"),item.launcher).mode!="account"
        with patch.dict(entry,argv=["/usr/bin/bash"]):
            assert not fed.installed(item.launcher, ("/usr/bin/bash",), entry)
        with patch.dict(entry,file="/tmp/copied.desktop"):
            assert policy(item).mode!="account"
        with patch.dict(entry,argv=["/usr/bin/bash"]):
            assert policy(item).mode!="account"
        c.copied.add(item.key)
        assert c.policy(item.key,stamp,args,None).mode!="account"
        c.copied.clear()
        choices=h/".config/pacific-spaces.json"
        choices.parent.mkdir(parents=True,exist_ok=True)
        choices.write_text("broken")
        assert policy(item).mode!="account"
        choices.unlink()
        row=app_permissions.FILE
        store=h/row
        store.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        store.write_text("broken")
        assert policy(item).mode=="isolated"
        store.unlink()
        for it in (item,candidates["foot"],candidates[fed.CLAUDE],candidates["org.gnome.Calculator"]):
            args,stamp=c.spec(it.key,it)
            assert c.handle(f"access {it.key}\t{stamp}\tisolated".encode(),lambda:False).startswith("changed")
            assert policy(it).mode=="isolated"
        c=app_service.Controller()
        c.look()
        assert all(policy(c.shared[a.key]).mode=="isolated" for a in (item,candidates["foot"],
                       candidates[fed.CLAUDE],candidates["org.gnome.Calculator"]))
        calc=candidates["org.gnome.Calculator"]
        assert c.handle(f"access {calc.key}\t{c.spec(calc.key,calc)[1]}\tnetwork".encode(),lambda:False).startswith("changed")
        c=app_service.Controller()
        c.look()
        assert policy(calc).mode=="network" and not policy(calc).account_home
        assert c.handle(f"access {item.key}\t{c.spec(item.key,item)[1]}\tnetwork".encode(),lambda:False).startswith("changed")
        assert policy(item).mode=="network"
        assert c.handle(f"revoke {item.key}\t{c.spec(item.key,item)[1]}".encode(),lambda:False).startswith("revoked")
        assert policy(item).mode=="isolated"
        print("Forged launchers, stale choices, saved restrictions, network-only mode and revocation passed.")
        assert assistant_service.cli_home()==account
        assert all(assistant_service.program(t)==str(tools/t) for t in ("codex","claude"))
        args=assistant_service.codex_args("codex",research=True,doctor=True)
        assert any(arg.startswith("tools.web_search.allowed_domains=") for arg in args)
        try:
            assistant_service.screen_research("UNSAFE_SOURCE",True)
            raise AssertionError("Expected a source warning")
        except assistant_service.ResearchAlert as warning:
            assert "Security alert" in str(warning)
        child,fd=terminal_service.spawn_pty(h)
        try:
            os.write(fd,b"nautica-he\t > guide && codex && claude && pwd > start-folder; exit\n")
            assert child.wait(timeout=10)==0
        finally:
            os.close(fd)
        assert "Show the current folder" in (account/"guide").read_text()
        assert all((account/file).read_text().strip()==str(account) for file in ("codex-result","claude-result","start-folder"))
        print("CLI discovery, interactive Terminal and account working directory passed.")
