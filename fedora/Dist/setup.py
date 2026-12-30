"""Review local hardware and start one of a fixed set of installer commands."""
import grp, os, platform, pwd, shutil, subprocess, sys
from pathlib import Path

ACTIONS = {"interactive":["reboot","interactive"], "auto":["reboot","auto"],
           "now":["now"], "check":["check"], "menu":["menu"], "repl":["repl"]}
DESKTOP = os.getenv("XDG_CURRENT_DESKTOP","").lower()
DISPLAY = bool(os.getenv("DISPLAY") or os.getenv("WAYLAND_DISPLAY"))
TERMINAL = sys.stdin.isatty() and sys.stdout.isatty()
ROOT = Path(__file__).resolve().parent


def existing():
    for lookup in (pwd.getpwnam,grp.getgrnam):
        try:
            lookup("admin")
            return True
        except KeyError:
            pass
    return os.path.lexists("/home/admin")


def specs():
    try:
        system = platform.freedesktop_os_release().get("PRETTY_NAME","Linux")
    except OSError:
        system = "Linux"
    cpu = next((s.split(":",1)[1].strip() for s in Path("/proc/cpuinfo").read_text().splitlines()
                if s.startswith("model name")),platform.machine())
    ram = int(Path("/proc/meminfo").read_text().split()[1])/1048576
    disk = min(shutil.disk_usage(path).free for path in ("/opt","/var","/tmp") if Path(path).exists()) / 1073741824
    gpu = "Software graphics available"
    if shutil.which("lspci"):
        try:
            data = subprocess.check_output(["lspci"],text=True,timeout=4,errors="replace")
            gpu = next((s.partition(": ")[2].split(" (rev")[0][:67] for s in data.splitlines()
                        if any(k in s for k in ("VGA compatible controller","3D controller","Display controller"))),gpu)
        except (OSError,subprocess.SubprocessError):
            pass
    firmware = "UEFI" if Path("/sys/firmware/efi").is_dir() else "BIOS"
    manager = Path("/etc/systemd/system/display-manager.service")
    dm = manager.resolve().stem if manager.exists() else "console login"
    return [f"{system}   ·   {platform.machine()}   ·   {firmware}   ·   {dm}",
            f"{cpu[:57]}   ·   {os.cpu_count()} threads", gpu,
            f"{ram:.1f} GiB RAM   ·   {disk:.1f} GiB free for staging   ·   {os.getenv('XDG_SESSION_TYPE','console')}"]


def prerequisites():
    if platform.machine() != "x86_64" or not shutil.which("rpm") or subprocess.check_output(
            ["rpm","-E","%fedora"],text=True).strip() != "45":
        sys.exit("This kit requires Fedora 45 x86_64. No boot changes made.")
    if not Path("/run/systemd/system").exists():
        sys.exit("Start on an installed Fedora system running systemd.")
    # Install by file capability to accept equivalent Fedora providers.
    files = ["/usr/bin/"+name for name in (
        "labwc","bwrap","grim","wayland-info","foot","desktop-file-validate","dbus-run-session",
        "rpm2cpio","rpmkeys","cpio","tar","zstd","grub2-editenv","pwscore","restorecon","useradd",
        "usermod","chpasswd","systemd-analyze")]
    files += ["/usr/lib64/libgtk-3.so.0","/usr/lib64/libswiftCore.so","/usr/share/X11/xkb/rules/evdev",
              "/usr/lib64/flexiblas/libflexiblas_fallback_lapack.so"]
    missing = [path for path in files if not Path(path).exists()]
    for module,pkg in (("gi","python3-gobject-base"),("cairo","python3-cairo"),("PIL","python3-pillow")):
        if subprocess.call(["python3","-IB","-c","import "+module],stderr=subprocess.DEVNULL):
            missing.append(pkg)
    if missing:
        print("DNF will show the transaction for missing Fedora prerequisites. Review it before confirming.",flush=True)
        if subprocess.call(["sudo","-k","--","/usr/bin/dnf5","install",*missing]):
            sys.exit("Prerequisite installation stopped. No boot changes made.")


def gtk_dialog(summary, rows):
    """Use the desktop's GTK dialog when its command-line frontend is absent."""
    try:
        import gi
        gi.require_version("Gtk","4.0")
        from gi.repository import Gtk, GLib
    except (ValueError, ImportError):
        return "menu"
    if not Gtk.init_check() or not hasattr(Gtk, "AlertDialog"):
        return "menu"
    loop = GLib.MainLoop()
    dialog = Gtk.AlertDialog(message="Set up Nautica Linux 2.0", detail=summary)
    dialog.set_buttons(["Cancel"]+[r[1] for r in rows])
    dialog.set_cancel_button(0)
    dialog.set_default_button(0)
    action = None
    def done(box, result):
        nonlocal action
        try:
            index = box.choose_finish(result)
            if 1 <= index <= len(rows):
                action = rows[index-1][0]
        except GLib.Error:
            pass
        loop.quit()
    dialog.choose(None,None,done)
    loop.run()
    return action


def choose(lines):
    unavailable = existing()
    rows = [("interactive","Guided at reboot","Keep the current accounts")]
    if not unavailable:
        rows.append(("auto","Automatic","Save an owner code and choose a password at first boot"))
    rows.append(("check","Check only","Test the offline kit without changes"))
    summary = "\n".join(lines)+"\n\nYou choose when to restart. The current desktop stays available."
    if unavailable:
        summary += "\nAutomatic mode is unavailable because admin already exists."
    if "pacific" in DESKTOP:
        program = ["./nautica-welcome",*lines,"existing" if unavailable else "new"]
    elif "kde" in DESKTOP and shutil.which("kdialog"):
        program = ["kdialog","--title","Nautica Setup","--menu",summary]
        for name,label,detail in rows:
            program.extend([name,label+" — "+detail])
    elif shutil.which("zenity"):
        program = ["zenity","--list","--radiolist","--title=Nautica Setup","--width=690","--height=405",
                   "--text="+summary,"--no-markup","--ok-label=Continue","--cancel-label=Cancel",
                   "--column=Use","--column=Action","--column=Installation","--column=What happens",
                   "--hide-column=2","--print-column=2"]
        for name,label,detail in rows:
            program.extend(["TRUE" if name=="interactive" else "FALSE",name,label,detail])
    else:
        return gtk_dialog(summary, rows)
    try:
        result = subprocess.run(program,stdout=subprocess.PIPE,text=True)
    except OSError:
        return "menu"
    if result.returncode == 1 and program[0] in ("zenity","kdialog"):
        return None
    if result.returncode:
        return gtk_dialog(summary,rows) if "pacific" not in DESKTOP else "menu"
    value = result.stdout.strip()
    return value if value in {r[0] for r in rows} else None


def main(args):
    if args == ["--prepare"]:
        prerequisites()
        return 0
    lines = specs()
    print("\n  NAUTICA   /   Fedora setup\n\n  "+"\n  ".join(lines)+"\n",flush=True)
    if args == ["--specs"]:
        return 0
    hold = args[:1]==["--terminal"]
    if hold:
        args = args[1:]
    action = args[0].removeprefix("--") if len(args)==1 else None
    if action=="cli":
        action="menu"
    if not args:
        action = choose(lines) if DISPLAY else "menu"
    if action == "menu" and TERMINAL and os.getenv("TERM","dumb") in ("","dumb"):
        action = "repl"
    if action is None and not args:
        return 0
    if action not in ACTIONS:
        sys.exit("Use ./nautica_setup.sh --help")
    if not TERMINAL:
        if not DISPLAY or hold:
            sys.exit("Use a local terminal for interactive setup.")
        if action == "now" and os.getenv("WAYLAND_DISPLAY") and shutil.which("foot"):
            return subprocess.call(["foot","-T","Nautica Setup — Installation progress","-W","87x26",
                                    "-f","monospace:size=11","-o","initial-color-theme=dark",
                                    "-o","colors-dark.background=102638","-o","colors-dark.foreground=e7f5ff",
                                    "-o","colors-dark.bright6=64dfdc","-o","pad=16x16",
                                    str(ROOT/"nautica_setup.sh"),"--terminal","--now"])
        for command in (["xdg-terminal-exec"],["konsole","-e"],["gnome-terminal","--"],["foot"],["xterm","-e"]):
            if shutil.which(command[0]):
                return subprocess.call([*command,str(ROOT/"nautica_setup.sh"),"--terminal","--"+action])
        sys.exit("Open a terminal and run ./nautica_setup.sh --cli")
    try:
        result = subprocess.call(["./Install.sh",*ACTIONS[action]])
        if result and action == "now":
            print("\n  Setup stopped. Review the message above before signing out.",flush=True)
        return result
    finally:
        if hold:
            input("\nPress Enter to close the setup terminal. ")


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (EOFError,KeyboardInterrupt):
        sys.exit(130)
