# Nautica workstation startup 1.3.0 · build 5

User 0101 + Codex

Tap **↓** or **↑** as soon as the waves appear. The first arrow pauses the countdown and moves the highlight. Press **Enter** to start the highlighted entry. Space pauses without changing the selection. You can also point and click.

**Arch Linux** starts after two seconds when a USB boot keyboard is ready. If the firmware has yet to expose one, **Keyboard 3 s** counts down while Nautica checks again. Once a keyboard is detected or those three seconds expire, the ordinary two-second countdown begins. Keys work during both countdowns. Firmware that exposes only a combined console may always show the extra check. If a USB hub stays offline, try a keyboard connected directly to the computer.

Mouse movement pauses the countdown. A click must start and finish on the same row. Press **Delete** when Nautica appears to open **Hardware tools**. Repeated presses work. The motherboard handles keys during its own startup, including its own Delete shortcut.

Hardware tools reports what Linux detects. It does not change motherboard settings. Press 1–4 or use the mouse to change tabs, R to rescan, M to sample memory or V to verify the loaded files. Enter or the blue button opens Recovery Desk. Use B twice to restart, P twice to power off or Esc to cancel. A failed input channel cannot request Recovery Desk.

**Anyone at the keyboard can open these recovery tools.** Both the independent LTS desktop and text console start without a code. The new RAM image runs its one local session as an unprivileged user, leaves internal filesystems unmounted and runs offline. Temporary files disappear on restart. Normal desktop login, administrator approval and older recovery images keep their existing authentication.

Press **7** for Bash with commands such as `lsblk -f`, `findmnt`, `ip`, `lsusb` and `nano`. Type `exit` to return. This shell uses only RAM.

To edit the installed system, press **A** for **Repair Arch**. Sign in with the local username and password of an administrator in the wheel group. Recovery checks the partition and filesystem IDs against the installation, reads the account files without journal replay, then mounts the verified Arch root read/write at `/mnt` after authentication. Check with `findmnt /mnt`. Use `journalctl --root=/mnt -b -1` to read a previous boot when persistent journals are available. This shell runs as root. Changes under `/mnt` persist. Other partitions including EFI stay unmounted. Type `exit` to sync and return to the desk. A missing or ambiguous match leaves the disk offline. The standalone preview has no binding.

## Fallback and rollback

Hold Space earlier during firmware handoff to reach systemd-boot. Choose Arch Linux there to bypass the picker. The original Arch, safe and LTS choices stay in place. On upgrades the previous 1.2.1, 1.2.0 and 1.1.0 menus and their direct entries remain available. Recovery in 1.1.0 still requires its code. Choose 1.3.0 entries for code-free recovery. The 1.3.0 text console is keyboard-only. Keep independent recovery media available.

The EFI menu reads the firmware console, extended text input and available USB boot keyboard handles. It can ask the firmware to connect a discovered keyboard. It never resets the USB controller or disconnects an existing driver. It cannot receive input from a device the firmware never exposes.

The EFI program uses the firmware graphics and pointer protocols. It tries 2560 × 1440, 1920 × 1080, 1280 × 720 and then the current mode. For an enumerated USB boot mouse with no pointer protocol, it tries the EDK II USB mouse driver in memory. It never disconnects another driver. When firmware does not expose a compatible interface use the keyboard. The EFI menu loads the selected kernel through its EFI stub on the same partition. If the loader returns an error the menu pauses for another choice.

From the verified private Nautica-Workstation-1.3.0 folder run ./workstation.py install from Arch, then review Pacific Admin. The installer checks the EFI partition, Arch options, current boot preferences and available space. It stages a separate nautica-startup-1.3.0 folder and four new loader entries, checks their contents, then selects nautica-13-menu.conf. It saves the previous preferences. The outer timeout is zero. The picker handles both countdowns. The loader, loader.conf and Arch files stay intact. No motherboard firmware update is involved. This kit is unsigned. Leave Secure Boot settings unchanged.

Use ./workstation.py remove to restore the previous selection and remove only verified 1.3.0 files. Both actions support --askpass for the packaged Pacific sudo dialog. Remove the kit before changing Arch kernel paths or options and rebuild the snapshot afterward. Ordinary kernel updates at the same paths use the updated files. Keep the local snapshot private. Do not interrupt an install or removal.

## Rebuild and rehearse offline

Use a fresh export of edk2-stable202611 with its submodules and the retained Linux build and tools. The EDK II headers and USB mouse driver retain upstream licensing. Use a fresh output path for each step.

~~~sh
boot/startup/mouse-driver "$edk"
python3 -IB boot/startup/graphical.py "$edk" "$work/menu"
python3 -IB boot/startup/image.py "$work/preview" --kernel "$hw"
boot/startup/workstation.py prepare "$work/kit" "$work/preview" "$work/menu/Nautica.efi"
python3 -IB boot/startup/test_workstation.py "$work/kit" "$work/preview" "$work/rehearsal"
python3 -IB boot/startup/check.py "$work/preview" "$work/proof" --runtime "$preview/runtime"
python3 -IB boot/startup/repair_check.py "$work/preview" "$preview/runtime" "$work/repair-proof"
python3 -IB boot/startup/picker_check.py "$work/rehearsal" "$preview" "$work/menu-proof" 2560x1440
~~~

The hub, late and absent keyboard tests disable PS/2. They check the first arrow in each direction without pressing Space, selection after the original timeout and startup with no keyboard. The rehearsal uses a disposable EFI disk with an independent variable store and diskless Arch probes. Never install the rehearsal or the old standalone GRUB preview. Only the workstation installer reads the real Arch entries.
