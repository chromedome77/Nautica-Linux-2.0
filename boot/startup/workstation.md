# Nautica workstation startup 1.2.0 · build 3

User 0101 + Codex

Leave the wave menu alone for two seconds to start **Arch Linux**. Press Space to pause, use the arrows and Enter, or point and click. Mouse movement pauses the countdown. A click must start and finish on the same row. Press **Delete** when Nautica appears to open **Hardware tools**. Repeated presses work. The motherboard handles keys during its own startup, including its own Delete shortcut.

Hardware tools reports what Linux detects. It does not change motherboard settings. Press 1–4 or use the mouse to change tabs, R to rescan, M to sample memory or V to verify the loaded files. Enter or the blue button opens Recovery Desk. Use B twice to restart, P twice to power off or Esc to cancel. A failed input channel cannot request Recovery Desk.

**Anyone at the keyboard can open these recovery tools.** Both the independent LTS desktop and text console start without a code. The new RAM image runs its one local session as an unprivileged user, leaves internal filesystems unmounted and runs offline. Temporary files disappear on restart. Normal desktop login, administrator approval and older recovery images keep their existing authentication.

## Fallback and rollback

Hold Space earlier during firmware handoff to reach systemd-boot. Choose Arch Linux there to bypass the picker. The original Arch, safe and LTS choices stay in place. On upgrades the previous 1.1.0 menu and its direct entries remain available, including their previous code requirement. Choose 1.2.0 entries for code-free recovery. The 1.2.0 text console is keyboard-only. Keep independent recovery media available.

The new EFI program uses the firmware graphics and pointer protocols. It tries 2560 × 1440, 1920 × 1080, 1280 × 720 and then the current mode. For an enumerated USB boot mouse with no pointer protocol, it tries the EDK II USB mouse driver in memory. It never disconnects another driver. When firmware does not expose a compatible interface use the keyboard. The EFI menu loads the selected kernel through its EFI stub on the same partition. If the loader returns an error the menu pauses for another choice.

From the verified private Nautica-Workstation-1.2.0 folder run ./workstation.py install from Arch, then review Pacific Admin. The installer checks the EFI partition, Arch options, current boot preferences and available space. It stages a separate nautica-startup-1.2.0 folder and four new loader entries, checks their contents, then selects nautica-12-menu.conf. It saves the previous preferences. The outer timeout is zero. The picker supplies the two seconds. The loader, loader.conf and Arch files stay intact. No motherboard firmware update is involved. This kit is unsigned. Leave Secure Boot settings unchanged.

Use ./workstation.py remove to restore the previous selection and remove only verified 1.2.0 files. Both actions support --askpass for the packaged Pacific sudo dialog. Remove the kit before changing Arch kernel paths or options and rebuild the snapshot afterward. Ordinary kernel updates at the same paths use the updated files. Keep the local snapshot private. Do not interrupt an install or removal.

## Rebuild and rehearse offline

Use a fresh export of edk2-stable202611 with its submodules and the retained Linux build and tools. The EDK II headers and USB mouse driver retain upstream licensing. Use a fresh output path for each step.

~~~sh
boot/startup/mouse-driver "$edk"
python3 -IB boot/startup/graphical.py "$edk" "$work/menu"
python3 -IB boot/startup/image.py "$work/preview" --kernel "$hw"
boot/startup/workstation.py prepare "$work/kit" "$work/preview" "$work/menu/Nautica.efi"
python3 -IB boot/startup/test_workstation.py "$work/kit" "$work/preview" "$work/rehearsal"
python3 -IB boot/startup/check.py "$work/preview" "$work/proof" --runtime "$preview/runtime"
python3 -IB boot/startup/picker_check.py "$work/rehearsal" "$preview" "$work/menu-proof" 2560x1440
~~~

The rehearsal uses a disposable EFI disk with an independent variable store and diskless Arch probes. Never install the rehearsal or the old standalone GRUB preview. Only the workstation installer reads the real Arch entries.
