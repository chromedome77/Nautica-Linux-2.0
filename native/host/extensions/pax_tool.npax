"""For people who make extensions: pacific-native extension new, check, test and pack. Extensions.md is the guide."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import sys
import tempfile
import threading
import time

from host.extensions import pax_format as pax
from host.extensions import pax_service
from host.extensions.pax_box import Box

MAIN = '''"""{name}: an extension for Pacific."""
import pacific

number = 0
while True:
    pacific.menu(f"{{number}}", ["This is {name}.", "It counts the seconds."], ["Start Again"])
    event = pacific.wait(pacific.settings["Seconds"])
    if event and event.name == "button":
        number = 0
    elif event is None:
        number += pacific.settings["Seconds"]
'''


def new(name):
    name = name.removesuffix(".pax")
    folder = Path(name+".pax")
    if not name or pax.clean(name, 40) != name or "/" in name or name.startswith("."):
        raise pax.Problems("Choose a name of up to 40 characters, without a slash.")
    word = re.sub("[^a-z0-9]", "", name.lower()) or "extension"
    folder.mkdir()
    for file, values in {
            pax.INFO: {"Name": name, "Identifier": "org.example."+("x" if word[0].isdigit() else "")+word, "Version": "1.0", "EntryPoint": "Main.py",
                       "NeedsPacific": ".".join(pax.pacific_version().split(".")[:2]), "RunsAtLogin": True,
                       "Description": "Counts the seconds in the menu bar.", "Author": "", "Symbol": "Clock", "Color": "Teal"},
            pax.PERMISSIONS: {"MenuBar": "Shows the seconds in the menu bar."},
            pax.SETTINGS: [{"Key": "Seconds", "Title": "Count every", "Type": "Number", "Minimum": 1, "Maximum": 10, "Unit": "s", "Default": 1}]}.items():
        (folder/file).write_bytes(plistlib.dumps(values, sort_keys=False))
    (folder/"Main.py").write_text(MAIN.format(name=name.replace('"', "'").replace("\\", " ").replace("{", "(").replace("}", ")")))
    print(f"“{folder}” is ready. Its text files are yours to change.\nTry it with:  pacific-native extension test \"{folder}\"")


def described(path):
    """Reads and checks it, and shows what the user will be asked."""
    extension = pax.read(path, pax.pacific_version(), code=True)
    print(f"{extension.name}, version {extension.version}")
    print("It would like to:" if extension.permissions else "It asks for no permission.")
    for permission in extension.permissions:
        title, more = permission.words
        print(f"  • {title}"+(f" ({more})" if more else "")+f"\n    Its reason: “{permission.reason}”")
    for remark in extension.remarks:
        print("Note:", remark)
    return extension


def check(path):
    described(path)
    print("Everything is in order.")


def pack(path):
    extension = described(path)
    target = Path(f"{re.sub(r'[/\s]+', ' ', extension.name)}-{extension.version}.pax")
    pax.pack(extension.files, target, extension.name.replace("/", " "))
    pax.read(target, pax.pacific_version())                 # the packed one has to pass as well
    print(f"“{target}” can be passed on. A double-click in Pacific-Native's Finder installs it.")


class Loud(Box):
    """Shows at once what the extension prints."""
    def listen(self):
        before, self.words = self.words, b""
        text = super().listen()
        for row in text.splitlines():
            print("  prints:", " "*(len(row)-len(row.lstrip()))+pax.clean(row, 300), flush=True)
        self.words = (before+self.words)[-4096:]
        return self.words.decode("utf-8", "replace")

    def reason(self):
        self.listen()                                       # what it printed last
        return super().reason()


def test(path, folders, values, agreed):
    """In the same sandbox as later, but with settings and copies of its own that are deleted at the end."""
    extension = described(path)
    if not agreed and extension.permissions and input("Is that all right? (y/n) ").strip().lower() not in ("y", "yes"):
        return 1
    permission = extension.permission("Folders")
    places = {}
    for folder in map(lambda f: Path(f).resolve(strict=True), folders):
        if not permission:
            raise pax.Problems("Permissions.plist doesn't ask for folders.")
        places["home:"+folder.name] = folder, folder.name
    pax_service.audit = lambda event: None                  # this isn't something that happened to the desktop
    with tempfile.TemporaryDirectory(prefix="pacific-extension-test-") as name:
        home, channel = Path(name)/"home", Path(name)/"channel"
        home.mkdir(mode=0o700)
        channel.mkdir()
        service = pax_service.Service(channel, home, pax.pacific_version(), Path(name)/"none", Loud)
        service.store.places = lambda write=False: places
        service.open()
        try:
            service.store.install(extension)
            item = service.store.items[extension.identifier]
            item["Folders"], item["Trial"] = list(places)[:4], False
            service.usable(extension.identifier)
            for value in values:
                key, _, text = value.partition("=")
                if key not in [s.key for s in extension.settings]:
                    raise pax.Problems(f"There is no setting “{pax.clean(key,40)}”.")
                service.set(extension.identifier, key, text)
            return watch(service, extension)
        except KeyboardInterrupt:
            print("\nEnded.")
            return 0
        finally:
            service.close()


def watch(service, extension):
    def typed():
        for line in sys.stdin:
            number = line.strip()
            if number.isdecimal():
                service.results.put(lambda n=number: service.press(extension.identifier, str(int(n)-1)))
                os.write(service.waker, b"x")
    threading.Thread(target=typed, daemon=True).start()
    print("It runs in the sandbox now. Control-C ends it. The number of a button and Return presses that button.\n", flush=True)
    service.watching = True
    service.start(extension.identifier)
    menu, notices, told, usage = None, 0, 0, time.monotonic()
    while runner := service.running.get(extension.identifier):
        service.step(0.5)
        if runner.menu and runner.menu != menu:
            menu = runner.menu
            print("  menu bar:", "  |  ".join([menu[0], *menu[1], *(f"[{n}: {text}]" for n, text in enumerate(menu[2], 1))]), flush=True)
        for number, title, text in service.notices:
            if number > notices:
                notices = number
                print("  notification:", title, "–", text, flush=True)
        if time.monotonic() > usage+10:
            usage = time.monotonic()
            print(f"  uses {runner.box.load*100:.1f}% of a processor core and {runner.box.memory/2**20:.0f} MB", flush=True)
    why = service.ended.get(extension.identifier, "").replace("It crashed and starts again. ", "")
    print("\nIt has ended.", why)
    return 0 if why == "It has finished its work." else 1


def main(arguments):
    parser = argparse.ArgumentParser(prog="pacific-native extension", description="Make, check and test extensions (.pax) for Pacific-Native.",
                                     epilog="The guide is /usr/share/doc/pacific-native/Extensions.md.")
    commands = parser.add_subparsers(dest="command", required=True, metavar="command")
    commands.add_parser("new", help="make a small extension that works, to start from").add_argument("name")
    commands.add_parser("check", help="say what is wrong with an extension").add_argument("path")
    trial = commands.add_parser("test", help="run it in the sandbox and show here what it does")
    trial.add_argument("path")
    trial.add_argument("--folder", action="append", default=[], help="a folder that it may open during the test")
    trial.add_argument("--set", action="append", default=[], metavar="Key=Value", help="a setting for the test; switches are 1 or 0")
    trial.add_argument("--yes", action="store_true", help="agree to its permissions without being asked")
    commands.add_parser("pack", help="make one file of it that can be passed on").add_argument("path")
    chosen = parser.parse_args(arguments)
    try:
        if chosen.command == "test":
            return test(chosen.path, chosen.folder, chosen.set, chosen.yes)
        return {"new": lambda: new(chosen.name), "check": lambda: check(chosen.path), "pack": lambda: pack(chosen.path)}[chosen.command]() or 0
    except pax.Problems as wrong:
        print("This has to be put right first:", *("  • "+text for text in wrong.found), sep="\n", file=sys.stderr)
    except FileExistsError as wrong:
        print(f"“{pax.clean(wrong.filename,200)}” already exists. Nothing was changed.", file=sys.stderr)
    except ValueError as wrong:
        print(pax.clean(wrong, 300), file=sys.stderr)
    except OSError as wrong:
        print(f"That didn't work: {pax.clean(wrong,300)}", file=sys.stderr)
    return 1
