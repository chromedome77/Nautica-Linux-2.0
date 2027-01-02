"""Small extensions for the tests."""
from pathlib import Path
import plistlib
import textwrap

INFO = dict(Name="Sample", Identifier="org.example.sample", Version="1.0", EntryPoint="Main.py", NeedsPacific="0.4", RunsAtLogin=True)


def make(folder, code="import pacific\npacific.wait()\n", permissions=None, settings=None, files=None, name="Sample.pax", **info):
    root = Path(folder)/name
    root.mkdir(parents=True)
    values = {key: value for key, value in {**INFO, **info}.items() if value is not None}
    (root/"Info.plist").write_bytes(plistlib.dumps(values))
    (root/"Permissions.plist").write_bytes(plistlib.dumps(permissions or {}))
    if settings is not None:
        (root/"Settings.plist").write_bytes(plistlib.dumps(settings))
    (root/"Main.py").write_text(textwrap.dedent(code))
    for key, data in (files or {}).items():
        path = root/key
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data if isinstance(data, bytes) else data.encode())
    return root
