# Pacific-Native icon sources

This subset of the original SVG artwork by [vinceliuice](https://github.com/vinceliuice) ships with the source so an Arch Linux build can run without installing third-party icon themes. Files are named for the Pacific role. Symlinks have been resolved. `symbols/76` has the information and warning signs of WhiteSur for questions. The `-trash-full` files are the full Trash of the same sets. The build rasterizes the sources and tints monochrome masks white.

* [WhiteSur](https://github.com/vinceliuice/WhiteSur-icon-theme), Arch package 2026.09.10-1, GPL-3.0-only. Includes the files without a set prefix.
* [McMojave-circle](https://github.com/vinceliuice/McMojave-circle), Arch package 2025.08.07.r8.a9e4b9b5-1, GPLv3.
* [Tela-circle](https://github.com/vinceliuice/Tela-circle-icon-theme), Arch package 2026_07_07-1, GPL-3.0-or-later.

`finder.svg`, `finder-smile.svg` and `stickies.svg` were drawn for Pacific and are not part of these sets. Both Finder faces follow pictures supplied by the user.

The additional Finder faces are vector renditions of user-supplied references. The cube with the N is Pacific's own mark, drawn by `cube.py`. The eight diagonal faces share the geometry of `finder-diagonal-ink.svg`. The palette table in `art.py` exports each variant as a separate SVG and PNG. These optional pictures are for the private Icon Studio library and are separate from the upstream themes.

The seven folders with metal rims follow user-supplied references. `folder-metal-graphite.svg` defines their shared profile, surface textures and rims. The build exports a standalone SVG and PNG for each finish.

`hybrid-*.svg` are the icons of the Pacific Shell apps that run as exceptions. Photos uses WhiteSur, as do the native `imagecapture.svg` and `preview.svg`. The other five come from PacificKit.

The package installs the original selected vectors under /usr/share/doc/pacific-native/icons and license texts under /usr/share/licenses/pacific-native. See [GPL v3](https://www.gnu.org/licenses/gpl-3.0.html).
