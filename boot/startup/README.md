# Nautica Linux Startup 1.1.0 · build 2

User 0101 + Codex · x86-64 UEFI · Linux 7.3.11 with a separate 6.18.71 LTS fallback

This recovery image runs in RAM after the motherboard firmware hands off to Linux. Keep the existing operating system and its boot entry intact. **Never use a firmware flash utility with this disk image.** No partition resize, firmware update, host boot entry or normal startup change is needed for the preview.

## Try it locally

In the private preview folder, run `sha256sum -c SHA256SUMS` and `./Start --code` in a private terminal. Keep the sign-in code separate from any boot media. Run `./Start` to launch QEMU. It attaches the image as a read-only VirtIO disk, uses a fresh temporary OVMF variable store and has no other disks, shared clipboard or network device. Maximize the preview for a larger display. Ctrl+Alt+G releases input.

During the two-second countdown, use the arrow keys and Enter. Letting it finish selects Linux Startup.

| Choice | What opens |
| --- | --- |
| Nautica Linux Startup | Hardware overview and diagnostics, then Enter for Recovery Desk |
| Recovery Desk | Direct sign-in using a separate LTS kernel and boot archive |
| Recovery console | LTS with a text login and tools, skipping the graphical interface |

In Linux Startup, use the mouse or press 1 through 4 for the overview, storage, PCI devices and diagnostics. R refreshes the hardware list. M tests a 32 MiB memory sample with two patterns. V checks the loaded programs, drivers, libraries and splash assets against a manifest in the archive. A missing sensor shows as unavailable. The sample cannot rule out a RAM fault elsewhere. The manifest detects accidental corruption and cannot establish the source of an image.

Enter opens the sign-in prompt. Type the code and press Enter. Recovery Desk provides the boot log, a file browser for temporary files, a hardware report and an unprivileged terminal. Open System Check to see available memory and the CPU sensor. M samples 32 MiB of memory and V verifies the recovery files. Both results remain visible until sign-out. Q closes the front window or signs out from the welcome screen. In text mode, 5 and 6 run the memory and file checks. From Startup, press P twice to power off or Esc to cancel. Work in RAM disappears on shutdown.

## Alongside Arch

The [workstation menu](workstation.md) starts Nautica Linux Startup after two seconds. Tap Space on the graphical menu to pause it. Hold Space earlier, during firmware startup, to reach the original systemd-boot menu. Select Arch for the normal desktop. The loader and motherboard firmware images stay in place. The supplied wave wallpaper appears during graphical loading and sign-in. Use the private code from the matching build.

## Limits and fallback

The startup panel runs as a separate unprivileged user before PAM sign-in. It reads Linux hardware reports. This profile leaves internal volumes unmounted and interfaces unconfigured. The VM repair, download and USB writing services are absent. The code gates the session. It does not encrypt the medium or protect against changes to the boot files.

The two LTS routes bypass the primary kernel and its archive. Select them manually at the next boot if the primary fails. All three routes share the bootloader and medium. If the medium fails, power down, disconnect it and use the existing boot drive. This is independent recovery media, with no ability to recover a motherboard that cannot start UEFI.

The GPT disk image uses 512-byte sectors and a FAT32 EFI partition with the removable x64 boot path. The partition grows with the measured payload when rebuilding. See `inventory.json` for exact sizes and hashes. The EFI chain is unsigned. Keep Secure Boot settings unchanged. Physical boot, display, keyboard, storage and sensor compatibility still require testing on the intended machine. The tests so far used virtual machines.

## Offline build and checks

Use the matching Arch build environment and verified Linux sources described in [the workstation build](https://github.com/chromedome77/nautica-linux-native/tree/native-0.4/boot/hardware). Retain the exact distribution LTS kernel, modules, Intel microcode, systemd-boot, fonts, runtime libraries and toolchain. Include mtools, dosfstools, librsvg, FFmpeg, Pillow and the private QEMU runtime. From the Native checkout, use empty output paths as an ordinary user.

```sh
boot/hardware/kernel "$linux_source" "$nvidia_package" "$work/hw"
python3 -IB boot/startup/image.py "$work/startup" --kernel "$work/hw"
python3 -IB boot/startup/check.py "$work/startup" "$work/proof" --runtime "$runtime"
python3 -IB boot/startup/tour.py "$work/proof" "$work/Tour.html"
```

The builder checks the kernel configuration and driver closure, validates the GPT and FAT and reads each boot file back from the finished image. Each build creates a new private recovery code and password hash. Never publish the output directory, code or module signing keys. Use a sibling `runtime` folder next to Start or pass `--runtime` with its absolute path.

The suite exercises native and scaled display modes, keyboard and mouse input, diagnostics, rejected and accepted sign-in, boot log, files, sign-out and shutdown. It replaces the main archive only in a disposable copy to exercise independent LTS recovery. It compares random virtual SATA and NVMe disks before and after each test. The screenshots in the optional offline tour come directly from those VMs.
