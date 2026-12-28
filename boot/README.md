# Nautica OS kernel and recovery preview

[Linux Startup](startup/README.md) boots a small, independent EFI disk image into diagnostics and Recovery Desk. It includes a separate LTS desktop and text console.

The separate [workstation trial](hardware/README.md) builds a RAM-only UEFI image with hardware drivers. Its userspace cannot run the VM repair path.

The [Nautica UEFI preview](firmware/README.md) adds virtual firmware setup, writable per-machine settings and separate read-only EFI disks for both workstation kernels.

This is an x86-64 QEMU/KVM development guest. Keep the complete build directory private. It includes a fresh login code, a writable test disk, a local model and private desktop binaries. No host filesystem, clipboard or firmware is shared with the guest.

## Try it

Run `./Start` in a terminal in the built preview directory. For the same six startup stages in the text-only fallback, run `./Start --plain`. Choose whether to show the guest code in the terminal. Type that code at the password prompt. The account is already selected. Maximize QEMU to enlarge the console. Ctrl+Alt+G releases input.

| Key | Boot choice | What runs |
|---|---|---|
| Enter or 0 | Recovery Desk | Compact LTS archive with offline tools, automatic memory selection |
| D | Download images | Recovery Desk with internet via QEMU |
| E | Export image | Read a named image from Work after shutdown and verify it again |
| 9 | Boot USB | Offline Desk with a new blank 128 MiB virtual USB for UEFI recovery |
| I | Installer USB | Offline Desk with Setup 1.3.0 and a new blank 7 GiB virtual USB |
| 8 | Current (Shoal build) | Copied distribution kernel and independent boot archive |
| 7 | Shoal with network | Experimental kernel with a QEMU adapter for the consoles only |
| 1 | Trial desktop | Custom Linux, checked system files, Nautica labwc and a sandboxed Swift desktop |
| 2 | Backup | Arch Linux LTS, independent boot archive and built-in desktop |
| 3 or 5 | Repair | LTS, automated repair and a graphical recovery terminal. 3 enables QEMU networking |
| 4 or 6 | Console | LTS direct to a Linux virtual terminal. 4 enables QEMU networking |

Select 1 to try Shoal offline. The launcher tries the selected desktop in a disposable QEMU overlay for up to 25 seconds before opening the normal window. It checks for the guest sign-in marker, then discards the probe. A failed trial tries the current kernel offline. Failure there selects the independent LTS archive. This protection covers kernel or archive failures before login. A sign-in marker cannot guarantee working video, successful authentication, or reliability after login. Use 2 or 6 for manual recovery. The preview does not install or select a kernel on the host.

Hold Shift and Delete, then press a number on the top row. 1–9 open independent consoles. 0 returns to the main screen. Sign in on each new console. A console stays signed in when switched away. Use Q to sign out. Save your edits, choose **8 Power off** and press **P** before restarting. On the desktop open a console first. The virtual ACPI power button also requests a disk flush and shutdown. Closing QEMU abruptly can lose writes.

## Recovery Desk

The Desk draws directly on the active Linux virtual terminal through DRM/KMS. It works when the main compositor is down. Drag a title bar to move a window or its striped lower corner to resize it. The first title button closes the window and the second zooms or restores it. Click a background window to bring it forward. Use the wheel for files and logs. T switches to text, G returns when graphics are available. Launch with `./Start --plain` to skip the graphical boot and Desk. The 1280 × 800 display falls back to text when KMS cannot present it.

With at most 6 GiB available on the host, Desk gets 768 MiB. Above that it gets 4 GiB. To choose a size, run `python3 -IB run.py . desk --memory 768` or use 4096. Add `--network` to opt in. At 3072 MiB and up the launcher can attach the separate read-only tools image. The model starts only when requested. Inside the guest, at 2 GiB available, the Desk caches its background, previews selected text files up to 64 KiB and reads the full startup log. Below 1 GiB available it releases those extras and keeps the last 16 KiB of the log. The guest checks during redraws and when idle. It never changes the VM's memory allocation during a session.

### Utilities

| Key | Tool | Use |
|---|---|---|
| 1 | System Check | Kernel, profile, file verification, memory, storage, boot log. Use D for the log and Page Up or Page Down to scroll. |
| 2 | Files | Browse Work with arrows, Enter and B for parent. N makes a file, F a folder, R renames. Y copies a file, M moves a file or folder, V pastes and C saves a .bak file. Existing destinations are protected. |
| 3 | Network | View the virtual link and addresses. Choose Check link and T to test DNS and HTTPS against example.org. |
| 4 | Repair System | Choose Review repair and confirm, or press Enter then R. Compare and restore the three desktop files on the guest disk. |
| 5 | Local AI | Ask Qwen offline when the tools volume is connected. It receives the text you enter. It cannot perform repairs. |
| 6 | Web Reader | Read HTTPS articles with the Tern helper when the tools volume is connected. The graphical repair profile uses Tern in Reader mode. |
| 7 | Terminal | Shoal in the Shoal trial, a basic shell in recovery. S opens the basic shell from the Shoal menu. Type exit to return. |
| 8 | Power Off | Save edits first and press P to confirm. |
| 9 | Boot USB or Install USB | Start with 9 or I, then choose Review USB and confirm, or press Enter then U. |
| I | Download image | Start with D, then select Network and Download image, or press I at the welcome window. |

Files and the text menu use Nautica Nano, also available as `nano FILE`. It handles regular text files up to 2 MiB. Ctrl+S or Ctrl+O saves, Ctrl+X closes, Ctrl+K cuts a line and Ctrl+U pastes it. Ctrl+A and Ctrl+E move to the start and end of a line. In the graphical repair terminal, Ctrl+Shift+C and Ctrl+Shift+V use the guest Wayland clipboard. Work lives on the guest disk in /system/Work. Without that disk, Desk runs in memory. Save nothing irreplaceable in this preview.

The basic shell also has ls, cat, ps, uname, dmesg, free, df, grep, less, sha256sum, ip, sleep, rm, sync, mv, cp, head, tail, clear, mkdir and date from BusyBox. The larger tools image includes curl, jq, ip, foot and Wayland clipboard tools. Files and Nano are built into the console executable.

### Small downloads and USB output

Choose D to use the host internet connection. Enter a direct HTTPS URL for an ISO or IMG, the publisher's 64-digit SHA-256 and a simple name such as `rescue.iso`. Use a trusted checksum. The downloader follows up to five HTTPS redirects, streams up to 2 GiB to Work, and publishes a nonempty file only on a match. Ctrl+C cancels. It never mounts or runs downloaded data. A matching digest alone cannot establish bootability or trustworthiness.

After powering off, run Start again and choose E. Enter the file name from the top level of Work and the publisher's SHA-256. The launcher reads that file from the unmounted guest disk with debugfs, verifies the bytes and saves a new file beside Start. It refuses to replace an existing destination. This is separate from the USB writer.

Choice 9 uses an independent LTS boot image for this QEMU machine. Its UEFI system has no dependency on a system disk or the tools volume. Keep the preview's private sign-in code. The VM product guard remains active. Choice I uses the existing, separately supplied x86-64 Setup 1.3.0 release for another machine, including its original package versions. It needs the exact local USB release named in run.py. The launcher verifies the full 7 GiB image against the release checksum before attaching it read-only.

The guest can write only to the new, empty virtual stick with the expected model, serial, capacity and removable flag. It checks every byte for zero, writes the first MiB last, flushes and compares the contents with the source. Shut down cleanly. The launcher checks the result again and publishes a new Nautica-USB or Nautica-Setup .img file beside Start. Discard incomplete .partial files. No physical device is connected or flashed.

## Boundaries and failure behavior

* The original offline kernel has no INET, network devices or loadable modules. The opt-in Shoal kernel has built-in IPv4, IPv6 and modern VirtIO networking. No adapter is attached by default. The desktop has a separate network namespace even in the connected trial. The Shoal configuration removes 32-bit execution, legacy VirtIO, legacy PTYs, wireless and physical GPU drivers. The --shoal-usb variant adds xHCI, USB HID and USB storage. Keep using distribution drivers and firmware on real hardware, including AMD APUs and Intel systems. It builds in Q35 storage, Bochs DRM, PS/2 input and virtual consoles. Keep the distribution LTS fallback independent. This kernel cannot drive a physical workstation. The launcher's direct kernel boot and the separate firmware tests do not install a boot entry.
* PID 1 starts in the initramfs. Early userspace owns the graphical startup, completed-stage bar, keyboard routing and PAM prompt. The build renders the Native Aurora mark, Inter and JetBrains Mono to fixed 1280 × 800 frames. A KMS scanout buffer hands the display over after PAM authentication. No credential bytes reach the renderer. The prompt is keyboard-only and input stays hidden. A missing mode or failed DRM operation falls back to a text VT. The guest uses a 12 × 26 console strike derived from JetBrains Mono Medium, with an emergency bitmap fallback. This is a virtual Bochs display. Physical GPU acceleration has not been tested. Progress counts completed stages. Only a coldplug pass uses udev. The main session keeps init, seatd, labwc, bubblewrap and PacificNative at idle. The Swift shell has a small built-in view set, transient home and no host launch broker. Input hotplug runs independently of the desktop.
* Recovery uses a separate read-only tools image and the same C++ menu on both a VT and an existing Wayland terminal. Edit the hex color variables in console.tcss to theme both. The builder reads the TCSS variables at build time. The guest needs no Python or Textual runtime. The direct console avoids seatd, udev coldplug, labwc and the Swift shell.
* Repair runs only from the explicit repair profile or after confirmation in a direct recovery console. PID 1 checks the VM product, disk serial, format and file metadata. It compares labwc, rc.xml and PacificNative with clean files from the recovery archive. Only mismatches are restored. Each replacement is checked and renamed separately after saving a .previous copy. A conflicting backup stops that replacement. A failed check keeps the primary binaries out of the session. This does not repair a broken filesystem or provide transactional rollback across the three files.
* The administrator is the fixed repair routine. No root password, browser running as root, remote listener or general privileged command channel is supplied. PAM gates interactive access. The menu, browser, model and compositor run as UID 1000 with no effective capabilities, no new privileges and a syscall filter. Image digests detect accidental corruption. They are local, unsigned and replaceable by the owner. Keep using disposable guests until signed media, encrypted volumes, failure recovery and physical hardware have been tested.
* If the compositor is killed, the main screen offers authenticated recovery. A frozen kernel, broken video hardware or unavailable external network still needs another recovery path. Shift+Delete is reserved in this VM. Press Shift first. The input broker combines PS/2, USB and already connected Bluetooth evdev keyboards through uinput. Relative mice use evdev directly. It tracks hotplug and releases held keys on disconnect. It logs device classes and VT changes without recording keystrokes. Use `./Start --usb` for emulated USB input. A Bluetooth device paired to the host appears through QEMU as emulated input. The VM includes no radio pairing service. Physical Bluetooth operation is unverified.

## Reproduce

Use a private Arch build folder outside the source checkout, an ordinary account, KVM and the local QEMU bundle from Pacific Arch Desktop VM. Run the workspace candidate check before building. Start from [Linux 7.3.11](https://cdn.kernel.org/pub/linux/kernel/v7.x/) and [verify the upstream signature](https://www.kernel.org/signature.html) on the uncompressed tar before extracting. The tested tar.xz SHA256 is `8113b22d40f3b971283e134e5c666b3ad7f3874d9c1e9bbc0356ca3ff6cfc65e`. The kernel script creates only build outputs. It never installs to /boot.

The build needs the kernel build tools including bc, flex, bison, libelf, OpenSSL and zstd. The image uses the shared release record and verified pacific-native archive, installed Arch LTS modules, initcpio BusyBox, font and cursor assets, PAM, libseccomp, bubblewrap, seatd, Mesa, kbd, cpio and e2fsprogs. The optional tools builder expects the local Tern.app, foot, wl-clipboard, curl, jq, Ollama's llama-server and the offline 1.3.0 model archive. Install libdrm, Cairo, libcurl, OpenSSL and FreeType development headers, JetBrains Mono, librsvg and ffmpeg for the display build. Python Pillow is used for screenshots. The firmware check also uses mtools, dosfstools and sfdisk. The locally installed libraries and applications must be trusted. No prebuilt kernel, credential, application or model is stored in this repository.

From the Native checkout, set WORK to the private build folder containing the verified Linux source tree. Use new output paths.

```sh
~/Projects/NauticaOS/Desktop/tools/nautica.py --candidate Native
boot/kernel "$WORK/linux-7.3.11" "$WORK/kbuild"
python3 -IB boot/build.py "$WORK/guest" --kernel "$WORK/kbuild"
python3 -IB boot/rescue.py "$WORK/guest/rescue.raw"
python3 -IB boot/media.py "$WORK/guest"
cp boot/Start boot/run.py boot/README.md "$WORK/guest/"
python3 -IB boot/check.py "$WORK/guest" "$WORK/proof" --online
python3 -IB boot/faults.py "$WORK/guest" "$WORK/faults"
runtime="$HOME/Downloads/Pacific Arch Desktop VM/runtime"
python3 -IB native/tests/boot/check.py "$runtime" "$WORK/efi" --kernel "$WORK/kbuild"
python3 -IB native/tests/boot/check.py "$runtime" "$WORK/emulated" --kernel "$WORK/kbuild" --accel tcg
```

To build the three-kernel Shoal profile, use these commands instead of the two original build commands. Use the same rescue, media, copy, test and EFI commands above with this output. The optional extra tests below use their own guest copies. Keep the guest-code and disk private.

```sh
boot/kernel "$WORK/linux-7.3.11" "$WORK/kbuild" --shoal-usb
python3 -IB boot/build.py "$WORK/guest" --kernel "$WORK/kbuild" --shoal "$HOME/Applications/Shoal.app/Contents/Helpers/shoal"
# After creating rescue.raw and running the profile checks
python3 -IB boot/fallback.py "$WORK/guest" "$WORK/fallback"
python3 -IB boot/tour.py "$WORK/guest" "$WORK/tour"
python3 -IB boot/gallery.py "$WORK/tour" "$WORK/Tour.html"
```

Run `python3 -IB boot/desk_check.py "$WORK/guest" "$WORK/desk-proof"` to exercise USB reconnection, mouse drag and resize, repeated saves, copy, rename, manual repair, refusal to overwrite a used stick, independent UEFI boot and the expanded profile. Add `--installer` for a disposable Setup copy and `--download URL SHA256` for the online reader and download/export checks. The keyboard harness expects a simple lowercase HTTPS link. The optional Setup test needs at least 7 GiB extra scratch space.

The gallery contains just the seven selected PNG captures, browser controls and local branding. It works from disk. Use Left and Right, Home and End, the thumbnails, or the Previous and Next buttons. Click the picture to zoom. Review the captures before sharing.

The profile suite makes its own guest copy. It sends virtual keystrokes, rejects a bad login, checks tasks and privilege flags, switches VTs, kills the compositor, damages a guest configuration, boots the fallback, repairs it and verifies saved file contents. It checks offline AI startup and exit, then removes the copied primary boot files and disk to exercise a diskless console. With --online it enables guest NAT during the network tests. Inspect the screenshots for visual results, browser content and AI text.

The offline fault suite deliberately damages private copies. It flips a byte in each boot or tool image and tests rejection. A separate test build of PID 1 pauses after the previous file and replacement reach disk. The harness kills that QEMU process before the rename, restores the ordinary startup archive and checks that another repair can resume. Existing files must have safe ownership and match the expected bytes to be reused. The suite also tests repeated repair, an unrelated backup, a redirected path, a wrong volume marker, deletion of all three components and 36 console transitions. Read-only filesystem checks and a known document detect collateral damage. This exercises one power-loss boundary. It cannot model every interruption or a drive that ignores flushes.

The independent EFI suite uses disposable GPT images, OVMF variables, systemd-boot and a tiny test initramfs. It checks a one-time LTS choice with a stale saved default, a return to the primary, a deliberate failed trial and two subsequent LTS selections. It verifies boot counting separately from the preview launcher. Real deployments still need a health check before marking a trial successful.
