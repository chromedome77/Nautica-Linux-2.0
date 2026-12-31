# Nautica Linux Startup 1.3.0 · build 5

User 0101 + Codex · x86-64 UEFI · Linux 7.3.11 with a separate 6.18.71 LTS fallback

This recovery image runs in RAM after the motherboard firmware hands off to Linux. Keep the existing operating system and its boot entry intact. **Never use a firmware flash utility with this disk image.** No partition resize, firmware update, host boot entry or normal startup change is needed for the preview.

## Try it locally

In the private preview folder, run `sha256sum -c SHA256SUMS`. Run `./Start` to launch QEMU. It attaches the image as a read-only VirtIO disk, uses a fresh temporary OVMF variable store and has no other disks, shared clipboard or network device. Maximize the preview for a larger display. Ctrl+Alt+G releases input.

During the two-second countdown, use the arrow keys and Enter. Letting it finish selects Linux Startup.

| Choice | What opens |
| --- | --- |
| Nautica Linux Startup | Hardware overview and diagnostics, then Enter for Recovery Desk |
| Recovery Desk | Direct access using a separate LTS kernel and boot archive |
| Recovery console | LTS with text tools, skipping the graphical interface |

In Linux Startup, use the mouse or press 1 through 4 for the overview, storage, PCI devices and diagnostics. R refreshes the hardware list. M tests a 32 MiB memory sample with two patterns. V checks the loaded programs, drivers, libraries and splash assets against a manifest in the archive. A missing sensor shows as unavailable. The sample cannot rule out a RAM fault elsewhere. The manifest detects accidental corruption and cannot establish the source of an image.

Enter opens Recovery Desk without a code. Recovery Desk provides the boot log, a file browser for temporary files, a hardware report and an unprivileged Bash terminal. Press 7 for commands or type `exit` to return. Open System Check to see available memory and the CPU sensor. M samples 32 MiB of memory and V verifies the recovery files. Both results remain visible until you leave the desk. Q closes the front window or returns from the welcome screen to Hardware tools. In text mode, 5 and 6 run the memory and file checks. From Startup, press B twice to restart, P twice to power off or Esc to cancel. Work in RAM disappears on shutdown.

## Alongside Arch

The [workstation drive picker 1.4.2](workstation.md) starts Nautica OS on Arch after a two-second countdown. Choose Options for Safe Mode, Linux LTS and the recovery tools. It allows up to three extra seconds for a late USB keyboard. The first arrow pauses and selects. Press Delete at the drive picker for Hardware tools. Early Space reaches the original systemd-boot menu. The standalone recovery disk starts diagnostics instead.

## Limits and fallback

Anyone with local access can open the recovery tools. The panel and desk use separate unprivileged accounts. The standalone image leaves internal disks offline. Only the [workstation installer](workstation.md) binds Repair Arch to the installed system. Press A there and authenticate as a local administrator to mount Arch read/write at `/mnt`. The recovery image has no network services. The VM repair, download and USB writing services are absent. No normal desktop sign-in or administrator rule changes.

The two LTS routes bypass the primary kernel and its archive. Select them manually at the next boot if the primary fails. All three routes share the bootloader and medium. If the medium fails, power down, disconnect it and use the existing boot drive. This is independent recovery media, with no ability to recover a motherboard that cannot start UEFI.

The GPT disk image uses 512-byte sectors and a FAT32 EFI partition with the removable x64 boot path. The partition grows with the measured payload when rebuilding. See `inventory.json` for exact sizes and hashes. The EFI chain is unsigned. Keep Secure Boot settings unchanged. Physical boot, display, keyboard, storage and sensor compatibility still require testing on the intended machine. The tests so far used virtual machines.

## Offline build and checks

Use the matching Arch build environment and verified Linux sources described in [the workstation build](../hardware). Retain the exact distribution LTS kernel, modules, Intel microcode, systemd-boot, fonts, runtime libraries and toolchain. Include mtools, dosfstools, librsvg, FFmpeg, Pillow and the private QEMU runtime. From the Native checkout, use empty output paths as an ordinary user.

```sh
boot/hardware/kernel "$linux_source" "$nvidia_package" "$work/hw"
python3 -IB boot/startup/image.py "$work/startup" --kernel "$work/hw"
python3 -IB boot/startup/check.py "$work/startup" "$work/proof" --runtime "$runtime"
python3 -IB boot/startup/tour.py "$work/proof" "$work/Tour.html"
```

The builder checks the kernel configuration and driver closure, validates the GPT and FAT and reads each boot file back from the finished image. Keep the output directory and module signing keys private. Use a sibling `runtime` folder next to Start or pass `--runtime` with its absolute path.

The suite exercises native and scaled display modes, keyboard and mouse input, diagnostics, sustained mouse input, USB reconnection, code-free entry, boot log, files, return, restart and shutdown. It replaces the main archive only in a disposable copy to exercise independent LTS recovery. It compares random virtual SATA and NVMe disks before and after each test. The screenshots in the optional offline tour come directly from those VMs.
