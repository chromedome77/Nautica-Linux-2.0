from pathlib import Path
import plistlib, sys, shutil
contents=Path(sys.argv[1])/"Mara.app/Contents"
info=contents/"Info.plist"
bundle=plistlib.loads(info.read_bytes())
source=plistlib.loads(Path("App/Info.plist").read_bytes())
assert bundle["CFBundleIdentifier"]==source["CFBundleIdentifier"]=="local.app.Mara"
bundle.update(source)
info.write_bytes(plistlib.dumps(bundle))
icons=contents/"Resources"
shutil.copyfile("App/Resources/AppIcon.png",icons/"AppIcon.png")
(icons/"AppIcon.svg").unlink(missing_ok=True)
