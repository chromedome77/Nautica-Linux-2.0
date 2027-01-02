# Hydra Headless

Run Nautica Terminal’s Hydra on a disposable Native desktop. Check a Sony RAW file in the installed Preview without opening any windows on the signed-in desktop.

```sh
hydra-headless check-raw "Sample.ARW"
hydra-headless command 'naut check hydra'
```

**Version 1.0.0 · Build 1** by User 0101 + Codex. The command uses the installed Native desktop, Pacific Pilot and LibRaw. It requires no account sign-in or model service.

## Install offline

From the collection root, use the [per-user Naut installation](../Naut/README.md#use-naut-from-an-ordinary-folder) on a machine with Native 234.1 or newer and Pacific Shell. Keep the local catalog and its matching repository.py together.

```sh
./hydra/pack "$HOME/.local/lib/naut"
naut check hydra
naut --dry-run install hydra
naut install hydra
hydra-headless --version
```

The [recipe](pack) adds one command package to a writable offline catalog. It checks the existing catalog pin, refuses conflicting packages and leaves unrelated archives alone. Repeating the install keeps the existing version.

## Check a photo

[check-raw](hydra-headless) copies one file into a fresh Pictures folder. A Hydra terminal asks LibRaw for the expected image size. Preview opens the picture from its thumbnail grid, switches to Actual Size, applies Improve Automatically, exports a 16-bit RGB TIFF, undoes the adjustment and exports again. The check reads the full frame header and byte count, both TIFFs’ dimensions, depth and decoded pixels, the saved settings and the RAW checksum. It discards the desktop and test files on exit. No photographs are included in the package.

The test uses a 1440 × 900 software display at 1× and develops the RAW file on the CPU. It exercises Preview’s File and Photo menus on Native 234.1. If those menus move, update the two menu selections and repeat the check.

## Run a command

`command` runs one trusted Bash job in temporary Pictures. Hydra returns its captured standard output and status when it ends. Use `--timeout 30` to limit the job to 30 seconds. The default is 120 seconds. A timeout returns 124. The desktop has a separate home, runtime folder and session bus. Jobs still run as your user and can reach files outside the temporary home. Run only trusted commands.

Run `python3 -IB hydra/test_package.py` to check the recipe, archive and refusals in a disposable library.
