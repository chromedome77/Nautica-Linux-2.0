# Nautica workstation startup 1.4.2 · build 8

User 0101 + Codex / Claude

**Nautica OS** starts the usual Arch Linux installation automatically. The white screen shows the Nautica disk and **Options**. Windows appears between them only if the same EFI partition contains an x64 EFI application at `EFI/Microsoft/Boot/bootmgfw.efi`. The icon identifies that path. The loader is opened only when you choose it. The picker does not search other drives or change the firmware boot order.

- Press **←** or **→** to select, then **Enter** to continue. Up and down also work. **Space** pauses the countdown.
- Click once to select, then click the blue arrow. You can also double-click a tile. Deliberate movement pauses the timer. The first position report and tiny pointer movements are ignored.
- Choose **Options** for Hardware Tools, Recovery Desk, Console, Safe Mode or Linux LTS. **Esc** or **Back** returns to the startup disks. From the main screen Esc selects Nautica OS and waits.
- Press **Delete** at the picker to go straight to Hardware Tools. The motherboard controls its own earlier Delete shortcut.

With a USB boot keyboard ready, Nautica gives you two seconds to choose. Otherwise it checks for a keyboard for up to three additional seconds. Keys work during both countdowns. Firmware exposing only a combined console may always show the extra check. If a hub stays offline, try a keyboard connected directly to the computer.

This version changes the picker. It reuses the verified Linux Startup 1.3.0 recovery payloads. Safe Mode and Linux LTS start the installed system. The other three choices start independent RAM tools. The labels describe what will start. EFI partition capacity would not tell you how much space is free on the installed system.

Hardware tools reports what Linux detects. It does not change motherboard settings. Press 1–4 or use the mouse to change tabs, R to rescan, M to sample memory or V to verify the loaded files. Enter or the blue button opens Recovery Desk. Use B twice to restart, P twice to power off or Esc to cancel. A failed input channel cannot request Recovery Desk.

**Anyone at the keyboard can open these recovery tools.** Both the independent LTS desktop and text console start without a code. The new RAM image runs its one local session as an unprivileged user, leaves internal filesystems unmounted and runs offline. Temporary files disappear on restart. Normal desktop login, administrator approval and older recovery images keep their existing authentication.

Press **7** for Bash with commands such as `lsblk -f`, `findmnt`, `ip`, `lsusb` and `nano`. Type `exit` to return. This shell uses only RAM.

To edit the installed system, press **A** for **Repair Arch**. Sign in with the local username and password of an administrator in the wheel group. Recovery checks the partition and filesystem IDs against the installation, reads the account files without journal replay, then mounts the verified Arch root read/write at `/mnt` after authentication. Check with `findmnt /mnt`. Use `journalctl --root=/mnt -b -1` to read a previous boot when persistent journals are available. This shell runs as root. Changes under `/mnt` persist. Other partitions including EFI stay unmounted. Type `exit` to sync and return to the desk. A missing or ambiguous match leaves the disk offline. The standalone preview has no binding.

## Fallback and rollback

Hold Space earlier during firmware handoff to reach systemd-boot. Choose Arch Linux there to bypass the picker. The original Arch, safe and LTS choices stay in place. On upgrades the previous 1.4.0, 1.3.0, 1.2.1, 1.2.0 and 1.1.0 menus and their direct entries remain available. Recovery in 1.1.0 still requires its code. Choose 1.4.2 entries for code-free recovery. The text console is keyboard-only. Keep independent recovery media available.

The EFI menu reads the firmware console, extended text input and available USB boot keyboard handles. It can ask the firmware to connect a discovered keyboard. It never resets the USB controller or disconnects an existing driver. It cannot receive input from a device the firmware never exposes.

The EFI program uses the firmware graphics and pointer protocols. It tries 2560 × 1440, 1920 × 1080, 1280 × 720 and then the current mode. For an enumerated USB boot mouse with no pointer protocol, it tries the EDK II USB mouse driver in memory. It never disconnects another driver. When firmware does not expose a compatible interface use the keyboard. The EFI menu loads the selected kernel through its EFI stub on the same partition. If a launch fails, the chosen tile stays selected. The menu shows the failed step and hexadecimal EFI status and waits for another choice. A failure after the kernel takes control still requires a manual restart.

From the verified private Nautica-Workstation-1.4.2 folder run ./workstation.py install from Arch, then review Pacific Admin. The installer checks the EFI partition, Arch options, current boot preferences and available space. It stages a separate nautica-startup-1.4.2 folder and four new loader entries, checks their contents, then selects nautica-142-menu.conf. It saves the previous preferences. The outer timeout is zero. The picker handles both countdowns. The loader, loader.conf and Arch files stay intact. No motherboard firmware update is involved. This kit is unsigned. Leave Secure Boot settings unchanged.

Use ./workstation.py remove to restore the previous selection and remove only verified 1.4.2 files. Both actions support --askpass for the packaged Pacific sudo dialog. The picker reads the current arch.conf, arch-safe.conf and arch-lts.conf directly. A valid options edit takes effect at the next boot and survives removal. Unsupported keys, duplicate options, additional initrds, malformed lines and unexpected kernel paths stop that choice. Correct a damaged entry before removal. Keep the original root and kernel paths for this kit. Do not interrupt an install or removal.

## Rebuild and rehearse offline

Use the verified Nautica-Startup-1.3.0 preview for the installer. Use a fresh export of edk2-stable202611 with its submodules and the retained Linux build and tools. The EDK II headers and USB mouse driver retain upstream licensing. Use a fresh output path for each step.

~~~sh
boot/startup/mouse-driver "$edk"
python3 -IB boot/startup/graphical.py "$edk" "$work/menu"
boot/startup/workstation.py prepare "$work/kit" "$preview" "$work/menu/Nautica.efi"
python3 -IB boot/startup/test_workstation.py "$work/kit" "$preview" "$work/rehearsal"
python3 -IB boot/startup/check.py "$preview" "$work/proof" --runtime "$preview/runtime"
python3 -IB boot/startup/repair_check.py "$preview" "$preview/runtime" "$work/repair-proof"
python3 -IB boot/startup/picker_check.py "$work/rehearsal" "$preview" "$work/menu-proof" 2560x1440
~~~

For a local interactive rehearsal, run `python3 -IB "$work/rehearsal/preview.py" --workstation --runtime "$preview/runtime"`. Normal, Safe Mode and LTS run diskless boot probes that power off the guest. The optional Windows test uses an EFI probe in a disposable copy. It does not run Windows.

The hub, late and absent keyboard tests disable PS/2. They check the first arrow in each direction without pressing Space, selection after the original timeout and startup with no keyboard. The rehearsal uses a disposable EFI disk with an independent variable store and diskless Arch probes. Never install the rehearsal or the old standalone GRUB preview. Only the workstation installer reads the real Arch entries.
