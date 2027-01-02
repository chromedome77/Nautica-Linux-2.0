# Naut installation

Naut uses a regular executable at `/nautica/System/Applications/Utilities/naut`. System data lives under `/nautica/System/Library/Naut`, including `repo.conf`, `catalog.json` and optional `Packages/`. Apps go to `/nautica/Users/<user>/Applications` and commands to `/nautica/Users/<user>/.local/bin`. The installer never moves a legacy home directory.

## Installation choices

- For a sealed Nautica desktop use [image staging](../boot/README.md). Changing the mounted system in place would invalidate its manifest.
- For a writable Nautica system run `bash Naut/install.sh` as a regular user. It requests approval and uses sudo for the new system files only. Existing installations are preserved.
- For a package build run `python3 -IB Naut/build.py /path/to/new-stage`. Supply `--packages /path/to/archives` to include the entire matching offline set. Use a trusted build directory. Review redistribution rights and privacy before making locally built files available to other accounts.

The source tree includes a 52-package catalog snapshot and no package binaries. The snapshot combines repository and local builds. Search, information and dry runs work without an archive mirror. Installations require matching archives or signed releases. Python 3.14, pacman, desktop-file-utils and Pacific are required on the target.

```sh
naut -Ss tern
naut -Si tern
naut -S desktop-full --dry-run
naut check all
naut -S tern
naut links --dry-run
naut links
```

The full desktop group adds apps and standard utilities to an existing Native desktop. The all group includes optional administrative and experimental tools. Missing system dependencies and conflicting destinations stop installation. Approval is interactive. The links command proposes individual compatibility symlinks and retains unrelated executables. Run it again after adding commands. The project checkout stays separate from installed binaries.

## Use Naut from an ordinary folder

Without the `/nautica` layout, copy `naut`, `repository.py`, `compatibility.py`, `catalog.json` and `repo.conf` to `~/.local/lib/naut` and link `~/.local/bin/naut` to the copied `naut`. It then uses your normal home directory. The `links` command needs the `/nautica` layout.

Pack finished app builds into that copy. The identifier, version and build must match the catalog. The tool writes `Packages/` and updates the catalog and its checksum there.

```sh
Naut/pack ~/.local/lib/naut "tern-chromium=Tern/Stage/Tern.app"
naut check tern-chromium
naut -S tern-chromium
```

Packing covers app bundles, not the command packages. Naut keeps existing apps and does not upgrade them in place.

## Release configuration

Remote sync defaults to disabled. Set release_key and review_key to different, independently verified Ed25519 public keys without comments. Keep the private keys off the repository. The owner uses the release helper to prepare, sign, review and verify assets from a trusted package directory. Publish the reviewed archives, catalog and two signatures as GitHub release assets tagged naut-stable. Set enabled to yes only after provisioning the keys. Run `naut -Sy` and `naut check all`. The client uses read-only downloads and checks the signed sequence, expiration and package hashes. Local state cannot prevent replay after cache deletion. Review the source and trust the initial installer separately.
