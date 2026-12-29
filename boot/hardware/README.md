# Workstation trial

Independent, RAM-only UEFI profile for the Intel Z890 workstation. The ordinary QEMU recovery target keeps its VM guard and its separate writable test volume. This profile compiles the repair code out, never mounts workstation volumes, leaves interfaces unconfigured and displays the detected devices in console item 4. Use Shift + Delete + 1 to sign in on the first console and 0 to return. The input broker watches for keyboard and relative mouse changes. USB reconnect was exercised in the recovery VM. Use a wired keyboard for the workstation trial. Physical reconnect and Bluetooth operation are unverified, and there is no pairing agent. The trial omits the download and USB writing services.

The 64-CPU build includes Intel microcode, NVMe, SATA, USB input and storage, Intel VT-d, KVM, VFIO, Intel Arc, NVIDIA open kernel modules, Realtek 8126, Intel AX210, Bluetooth and audio support. For the A380 the loader requests i915. The Xe module is available for separate testing. Driver presence and matching PCI aliases do not establish physical operation. Userspace still uses software rendering. Binding graphics to VFIO is outside this boot target.

## Checking the desktop version

The trial reads the Native release from the workspace manifest and verifies its package digest. Check the native field of the generated inventory.json against the build shown in Calculator → About Calculator. The trial mounts the package metadata read-only. Both kernels use the Coast desktop and the same built-in views. The temporary session omits the Hybrid folder service and can report that shared folders are unavailable.

For VM Manager RAM profiles, use **Login Code** and type the code into the focused guest. Dots indicate input. Use Backspace to correct a digit or Ctrl+U to clear the field. Press Enter or click the blue arrow.

After a Native update, rebuild the trial and both firmware disks together. Keep the matching guest code with each private set. VM Manager imports create independent copies, so an already imported disk keeps its original desktop.

## Build and test

Start from signature-verified Linux 7.3.11 sources, the matching NVIDIA open DKMS archive, the installed LTS kernel with its matching modules and the firmware packages on the build machine. The scripts check the NVIDIA and regulatory package digests, Native release archive, module ABI, required aliases, custom module signatures and dependency closure. Run as the normal desktop user. Use a fresh private output directory. The boot lab prerequisites also apply, plus mtools, dosfstools, util-linux, kmod and zstd.

```sh
boot/hardware/kernel "$linux_source" "$nvidia_package" "$work/hw"
python3 -IB boot/hardware/image.py "$work/trial" --kernel "$work/hw" --regdb "$wireless_regdb"
python3 -IB boot/hardware/check.py "$work/trial" "$work/proof"
```

The inventory identifies both kernels, included modules, PCI probes and file hashes. The test boots both kernels and then the EFI image under KVM. It checks 20 online logical CPUs, USB keyboard login and console switching, a rendered desktop, the device report, clean power-off and unchanged random NVMe and SATA disks. The machine boots from the EFI image first so firmware need not scan the random disks. The FAT volume occupies the EFI partition inside the larger GPT container.

Keep the generated signing material in the private build tree. The module signature policy does not sign the EFI boot chain. Keep guest-code and the images private. The four firmware choices are main, LTS and basic console variants that skip physical GPU startup. A physical cold boot, display handoff, firmware loading, network association and passthrough still need separate checks. No host installer or boot entry is included.
