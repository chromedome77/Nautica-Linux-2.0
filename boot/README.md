# Nautica system image and boot menu

## Image installer

Build the [Terminal sources](../native/README.md) against the matching host. In the root image assembler run the following after assembling the Native payload, before normalizing permissions, hashing or sealing the system slot. Use a fresh writable build tree. The tool never edits a mounted system.

```sh
python3 -IB boot/stage.py /path/to/unsealed/system-1
```

For the 226.1 root trial assembler, apply [the assembler patch](assembler.patch) in a disposable root image source checkout with the Naut, native and boot tools in the corresponding directories. The patch calls the staging step automatically. Run this step only once. The base trial installer refuses to overwrite an existing deployment. Its archive limit is 256 MiB, so ship offline archives separately.

For larger standalone staging trees, pass `--packages /path/to/archives` to include verified offline packages. The step installs the Naut executable, catalog and configuration, the Terminal Firefox request helper, the Applications service hook, and the boot menu tool. Keep the original verified image available while testing a new build.

## Promoting the running trial

This policy applies to the Nautica 1.4.2 systemd-boot installation with the trial on the same EFI partition. Boot the trial successfully first. The regular account plan uses the firmware's last boot snapshot. The privileged plan checks live files. From a source checkout use `./boot/nautica-menu` in place of the installed absolute path.

```sh
nautica-menu plan
sudo /nautica/System/Applications/Utilities/nautica-menu plan
sudo /nautica/System/Applications/Utilities/nautica-menu apply
```

After approval the tool retains the running trial as the persistent default, the 1.4.2 graphical menu, and 1.4.2 Recovery Desk as the LTS backup. The trial identifier and kernel arguments stay intact. It moves only recognized superseded Nautica entry files to `/boot/nautica-menu-archive-142`. Arch entries, EFI executables, recovery payloads and firmware boot order remain in place. No reboot is requested. Check `bootctl list` before restarting. The existing timeout stays unchanged.

To undo, run `sudo /nautica/System/Applications/Utilities/nautica-menu restore` before disabling the trial or uninstalling the recovery kit. The utility verifies archive hashes and refuses destination conflicts. It attempts rollback on a reported failure. A power loss during a file move may need manual recovery from the archive. This tool does not edit GRUB or other EFI partitions.
