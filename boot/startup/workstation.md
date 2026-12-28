# Nautica workstation boot menu 1.1.0

The existing systemd-boot loader hands off to a separate graphical GRUB application on the same EFI partition. GRUB tries 2560 × 1440, 1920 × 1080 and 1280 × 720 in that order. Firmware support determines the mode. The GRUB timer selects **Linux Startup 1.1.0 after two seconds**. This starts RAM-only diagnostics. Select Arch Linux for your usual desktop.

- Tap Space on the graphical screen to pause, then use the arrows and Enter. Recovery Desk and Recovery console start the independent LTS archive.
- Hold Space earlier, as the firmware starts, to reach systemd-boot. The three original Arch options and three direct Nautica Linux routes work independently of GRUB. This menu has no second timed delay.
- Before restarting, run `~/Projects/NauticaOS/Previews/Nautica-Startup-1.1.0/Start --code` privately to read the Recovery Desk code. Keep it separate from the boot partition. Have a wired keyboard and a separate recovery medium available for first physical use.

## Install and undo

From the private Nautica-Workstation-1.1.0 directory on the intended Arch system, check the trusted SHA256SUMS against the separate source kit. Run `./workstation.py install` as the desktop user and review Pacific Admin. Use `./workstation.py remove` from the regular Arch system to restore the previous boot settings and remove matching files. If the broker cannot recognize a desktop after an in-session update, either wait until the next normal login or use the packaged Pacific sudo dialog with `--askpass` after the chosen action. The installed menu is unsigned. Leave Secure Boot settings unchanged.

The installer verifies the active EFI partition and its contents. It adds four files under /boot/loader/entries and a private /boot/nautica-startup-1.1.0 directory. The directory holds the separate menu application, kernels, RAM archives, Arch boot commands and previous boot preferences. The three Arch commands use the kernel paths, initrd paths and options read from the current local entries at installation. Keep this snapshot private. The loader executable, loader.conf and Arch files stay intact. Only the systemd-boot entry preference and timeout change. The outer timeout is zero. The inner menu supplies the two seconds.

If Arch boot options or paths need to change, remove the kit before editing them and rebuild the menu afterward. Routine kernel updates at unchanged paths use the new files. The installer refuses unknown layouts and the remover refuses changed files or settings. Checksums detect mismatches against the retained record. Do not interrupt power during installation. If the boot partition itself fails, use independent recovery media.

## Offline build and test

Use the verified Startup preview, the extracted Arch GRUB tools and modules, Inter, librsvg, mtools and distribution kernels from the matching offline kits. From the Native source tree run as an ordinary user with fresh output directories.

```sh
python3 -IB boot/startup/graphical.py "$grub/usr" "$work/menu"
boot/startup/workstation.py prepare "$work/kit" "$preview" "$work/menu/Nautica.efi"
python3 -IB boot/startup/test_workstation.py "$work/kit" "$preview" "$work/rehearsal"
python3 -IB boot/startup/grub_check.py "$work/rehearsal" "$preview" "$work/proof" 2560x1440
```

The rehearsal builds a disposable EFI disk with the original bootloader, the production menu and separate Arch kernel probes. It exercises the menu without mounting the workstation's filesystems. Never install the rehearsal image, its synthetic Arch configurations, or the standalone GRUB preview on hardware.
