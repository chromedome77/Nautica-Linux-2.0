# Opening a document

Finder reads [LaunchServices.plist](icons/LaunchServices.plist) for the system declarations. The host checks launchers and actual file types independently. A declaration cannot authorize a program, a package installation or additional file access. The longest matching suffix wins, so package archives such as .pkg.tar.zst can use Pacific Installer alongside .tar.zst archives in Roller. Apple flat .pkg files go to Roller for XAR inspection. A .ppm extension alone is ambiguous because portable pixmaps use it too.

* Open With chooses a viewer once. Always Open With remembers the file in the Finder preference domain. The checkmark identifies that file’s saved choice. Moves and renames in Finder update the stored path, including renames in Projects. Choose Change All in the same submenu and confirm to use the viewer for the extension.
* Get Info → Open with lets you choose a viewer. Change All asks before applying it to other files with the same extension. The account's extension overrides live in ~/Library/Preferences/org.pacific.LaunchServices.plist. The host imports the older Native Extensions group on the first change.
* System Settings → Default Apps handles category preferences. Reset All clears per-document and extension choices and resets categories. MIME preferences shared with Hybrid stay in the Pacific-specific configuration file.
* Double-clicking a small UTF-8 shell script opens a read-only preview. The viewer allows Edit a Copy. Double-clicking a supported local picture opens Preview. Space opens Quick Look for cached JPEG and PNG pictures. Other supported local formats use Preview directly.

After installing the document apps, run tools/register-documents from the Native repository to apply the declared defaults to a Pacific account. It skips absent handlers, keeps explicit Pacific choices and backs up the previous files before changing them. The command does not alter the default applications of unrelated desktop sessions.

When adding a type, check the decoder, both local and shared storage, Open With and the isolation policy. Run the document and default app tests, the Swift behavior suite, tests/quick_pictures.py and tests/viewer_continuity.py. A declared handler cannot guarantee that every codec, archive or file is readable.
