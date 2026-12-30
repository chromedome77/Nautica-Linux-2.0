"""No privilege or boot changes. Check terminal routes and failure boundaries."""
import os, pexpect, runpy, shutil, subprocess, tempfile
from pathlib import Path
from unittest.mock import patch
from types import SimpleNamespace

here = Path(__file__).resolve().parents[1]
dist = here/"Dist"
boot = runpy.run_path(str(dist/"boot.py"))
setup = runpy.run_path(str(dist/"setup.py"))
entry = """title Fedora Linux
version 45
linux /vmlinuz-45
initrd /initramfs-45.img
options root=UUID=dummy ro rootflags=subvol=root rhgb quiet
grub_users $grub_users
grub_arg --unrestricted
"""
for role in ("setup","normal","sos"):
    result = boot["entry_text"](entry,role)
    assert "root=UUID=dummy ro rootflags=subvol=root" in result
    assert "grub_users $grub_users" in result
    assert ("nautica.setup=1" in result)==(role=="setup")
    assert ("systemd.unit=multi-user.target" in result)==(role=="sos")
    assert ("systemd.mask=nautica-firstboot.service" in result)==(role=="sos")
    assert ("rhgb quiet" in result)==(role=="normal")
    assert "admin" not in result

with patch("pwd.getpwnam",return_value=SimpleNamespace(pw_name="admin")):
    assert setup["existing"]()
    try:
        boot["available"]()
        raise AssertionError("Existing admin was not protected")
    except RuntimeError as e:
        assert "preserved" in str(e)
with patch("subprocess.run") as command:
    command.return_value=SimpleNamespace(returncode=0,stdout="auto\n")
    with patch.dict(setup["choose"].__globals__,{"DESKTOP":"kde","existing":lambda:False}),patch("shutil.which",return_value="/usr/bin/kdialog"):
        assert setup["choose"](["Fedora"])=="auto"
        assert command.call_args.args[0][0]=="kdialog"
        command.return_value=SimpleNamespace(returncode=0,stdout="invalid\n")
        assert setup["choose"](["Fedora"]) is None
print("GRUB flags, account preservation and KDE dispatch passed.")
with tempfile.TemporaryDirectory() as d:
    env=dict(PATH="/usr/bin",HOME=d,TERM="xterm-256color",LANG="C.UTF-8")
    def open_cli(*args):
        return pexpect.spawn(str(here/"nautica_setup.sh"),list(args),env=env,encoding="utf-8",timeout=20,dimensions=(30,92))
    with open_cli() as shell:
        shell.expect("Guided install on reboot")
        shell.send("j")
        shell.send("r")
        shell.expect("Command shell")
        shell.sendline("help")
        shell.expect("reboot interactive")
        shell.sendline("check")
        shell.expect("Offline staging passed")
        shell.sendline("quit")
        shell.expect(pexpect.EOF)
    with open_cli("--repl") as shell:
        shell.expect("Command shell")
        shell.sendline("unknown ; echo never")
        shell.expect("Unknown command")
        shell.sendline("quit")
        shell.expect(pexpect.EOF)
    copy = Path(d)/"incomplete"
    copy.mkdir()
    for name in ("SHA256SUMS","nautica_setup.sh"):
        shutil.copy(dist/name,copy/name)
    result=subprocess.run([copy/"nautica_setup.sh","--auto"],env=env,stderr=subprocess.PIPE,stdout=subprocess.PIPE)
    assert result.returncode and b"complete, original Dist" in result.stderr
print("Console menu, REPL, command filtering and incomplete-kit refusal passed.")

# Exercise the real RPM validation with the privileged transaction stubbed out.
# The current active manager must match and RPM must recognize all owned files.
package, checksum = boot["login_package"]()
update = boot["update_login"]
with patch.dict(update.__globals__, needs_login_update=lambda:False), patch("subprocess.run") as transaction:
    update(package, checksum)
    transaction.assert_not_called()

with patch.dict(update.__globals__, needs_login_update=lambda:True):
    try:
        update(package, "0"*64)
        raise AssertionError("Changed package accepted")
    except RuntimeError as error:
        assert "Changed Pacific Login" in str(error)
    original_run = subprocess.run
    transactions = []
    def rehearsal(command, **kw):
        if command[:2] == ("rpm", "-qp"):
            return original_run(command, **kw)
        if command[:2] == ["rpm", "-V"]:
            return SimpleNamespace(returncode=int(bool(local_edit)), stdout=local_edit)
        if command[0] == "/usr/bin/dnf5":
            assert list(command[1:]) == ["--disable-repo=*", "--assumeyes", "install", package]
            transactions.append(command)
            return SimpleNamespace(returncode=0)
        assert command == ("rpm","-q","pacific-login"), command
        return SimpleNamespace(returncode=0, stdout=boot["LOGIN_NEW"]+"\n")
    with patch("subprocess.run", rehearsal):
        local_edit = "S.5....T.    /usr/libexec/pacific-login/pacific-login\n"
        try:
            update(package, checksum)
            raise AssertionError("Replaced a local login build")
        except RuntimeError as error:
            assert "locally modified" in str(error)
        assert not transactions
        local_edit = "S.5....T.  c /etc/pacific-login/greetd.toml\n"
        update(package, checksum)
        assert len(transactions)==1
print("Pacific Login package identity, offline transaction plan, local changes and manager guard passed.")
