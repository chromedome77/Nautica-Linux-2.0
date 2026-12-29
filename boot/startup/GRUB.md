# Nautica startup menu · GRUB 2.16 preview 1.1.1

From the private Nautica-GRUB-1.1.1 folder, verify `sha256sum --check --quiet SHA256SUMS` and run `./Start` for a 2560 × 1440 guest display or `./Start --1080p` for 1920 × 1080. Keep the matching Nautica-Startup-1.1.0 folder beside this folder. It supplies the runtime and the recovery code. Use its `./Start --code` in a private terminal to read the code before starting a test.

With no input, Linux Startup opens after two seconds. Tap Space during the countdown to pause. Move with the arrow keys and select with Enter. Recovery Desk and the text console use a separate LTS kernel. The last three choices boot Arch kernels with a diskless test program that prints the kernel version and powers off the guest. The middle Arch choice passes nomodeset. No Arch root filesystem or personal files are attached.

This is a QEMU rehearsal of a graphical menu, with no host disk, network or persistent variables. Keep it separate from the workstation installation. The workstation builds a separate menu for the real Arch entries and retains systemd-boot as the fallback. Never install this test image as a desktop bootloader. A monitor's native resolution and the modes offered by its firmware may differ. Display scaling in the Linux desktop is separate from GRUB resolution.

## Header artwork

GRUB and the EFI picker use the [same navy header](../../assets/nautica/Nautica-Header.svg). Its mint N is the first letter of Nautica. The build places the wave behind a shaded area for the countdown. The SVG stays on the build machine. Include it at its repository path when exporting a standalone source kit.

## Build offline

Use the signed Arch GRUB package extracted under a temporary directory without installing it. Keep the verified GRUB package, Inter, librsvg, main and LTS Arch kernels, GNU C toolchain, mtools and the matching Startup kit. From a Native source tree run the following as an ordinary user with fresh paths. The supplied Waves.jpg is the user's wallpaper. Inter is distributed under the SIL Open Font License. GNU GRUB is distributed under the GNU GPL.

```sh
python3 -IB boot/startup/grub.py "$grub/usr" "$preview" "$out" 2560x1440
python3 -IB boot/startup/grub_check.py "$out" "$preview" "$proof" 2560x1440
```

The guest checks the automatic default, the highlight after Space and arrow keys, both LTS sign-ins and the three Arch probes. Repeat with 1920x1080 and fresh paths. Keep the two image directories as 1440p and 1080p and copy GrubPreview as Start beside them. Keep test images, login codes, working files and logs outside Git.
