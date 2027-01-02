# Nautica system image and boot menu

## Image installer

Use a verified [Native package](../docs/Native-install.md) matching this checkout. As a regular user, choose an absent staging directory. Run from the repository root.

```sh
python3 -IB boot/stage.py ./System.new --native /usr/lib/pacific-native
```

This creates a staging directory only. Keep the installed System read-only. The trial uses a separate home for everyday files. Terminal still runs with the account’s permissions and can reach the host home. For a development shell limited to a selected host project with temporary caches and no network, use `develop --isolated PROJECT_NAME`. Plain `develop` opens the regular host environment.

## Promoting the running trial

This policy applies to the Nautica 1.4.2 systemd-boot installation with the trial on the same EFI partition. Boot the trial successfully first. The regular account plan uses the firmware's last boot snapshot. The privileged plan checks live files. From a source checkout use `./boot/nautica-menu` in place of the installed absolute path.

```sh
nautica-menu plan
sudo /nautica/System/Applications/Utilities/nautica-menu plan
sudo /nautica/System/Applications/Utilities/nautica-menu apply
```

After approval the tool retains the running trial as the persistent default, the 1.4.2 graphical menu, and 1.4.2 Recovery Desk as the LTS backup. The trial identifier and kernel arguments stay intact. It moves only recognized superseded Nautica entry files to `/boot/nautica-menu-archive-142`. Arch entries, EFI executables, recovery payloads and firmware boot order remain in place. No reboot is requested. Check `bootctl list` before restarting. The existing timeout stays unchanged.

To undo, run `sudo /nautica/System/Applications/Utilities/nautica-menu restore` before disabling the trial or uninstalling the recovery kit. The utility verifies archive hashes and refuses destination conflicts. It attempts rollback on a reported failure. A power loss during a file move may need manual recovery from the archive. This tool does not edit GRUB or other EFI partitions.
