# Nautica VM Manager

**1.3.0 · Build 4** &nbsp; / &nbsp; Swift + Rust for Nautica OS &nbsp; / &nbsp; QEMU + KVM

Choose a machine, check its boot files and adjust its hardware from one window. The dashboard shares its chip illustration and colors with Firmware Lab in the full desktop sources.

**Try it on an installed system** · Open **Nautica VM Manager** in Spotlight, select **Nautica OS** and choose **Check**. With the hardware preview installed, the status line confirms the kernel and boot archive hashes. This leaves the machine powered off. For a source build, see [Reproduce](#reproduce).

![Light dashboard showing KVM availability, the two Nautica machines and hardware settings](Images/Overview.png)

*The selected guest, power controls and KVM status stay above the library.*

## From Nautica Terminal

Use the same VM library and per-user libvirt session from a terminal, even with the window closed. To install the command once, link the installed worker into your personal bin folder.

~~~sh
mkdir -p "$HOME/.local/bin"
ln -s "$HOME/Applications/Nautica VM Manager.app/Contents/Helpers/machines" "$HOME/.local/bin/nautica-vm"
nautica-vm list
nautica-vm check primary
nautica-vm status backup
~~~

Use **primary** for Nautica OS, **backup** for LTS or a full UUID from **list** for a disk. Run **start** for a window or **headless** for a guest without a display. **pause**, **resume** and **shutdown** each take the same VM argument. Shutdown sends a request. Check **status** until the guest reports Off. **--json** before a command returns the window’s report. Use **--help** for import and hardware controls.

When Nautica Terminal omits display settings, the worker accepts one private Nautica seat for the signed-in account. It refuses an ambiguous choice. A brief collision with a refresh waits up to two seconds for the shared lock. Reconnect reads the guest state again. If the connection drops during an operation, check status before repeating it. The command cannot grant KVM access or recover a crashed guest.

## Navigation

Use **↑** and **↓** to select a machine. **Tab** and **Shift-Tab** move between controls. **Return** or **Space** activates the focused control. **Esc** clears focus. Use **⌘O** for New or Import, **⌘R** to refresh and **⌘L** for Firmware Lab.

<details>
<summary>Compact window in dark mode</summary>

![Nautica OS LTS selected in a compact dark window with keyboard focus on the eight-CPU setting](Images/Compact.png)

*Both built-in machines fit at the smallest window size. The library adds page buttons for larger collections.*

</details>

## Run

With the installed app and both firmware previews present, run `vm-manager/register` as the desktop user. It restores missing shortcuts and preserves existing custom launchers. Search for **Nautica VM Manager**, **Nautica Firmware Lab** or **Nautica UEFI (VM)**. The latter opens the graphical setup for the virtual board. Both firmware tools use QEMU. Keep their files away from motherboard flash tools.

Use **Firmware Lab** to open the separate UEFI test board in the full desktop sources in the local browser. It has independent firmware slots and fresh variable storage for every trial.

Start either Nautica RAM profile with **Start VM**. Use **Login Code** for the temporary credentials. The two profiles use the verified image set in `~/Projects/NauticaOS/Previews/Hardware-7.3.11-nautica`. Network and clipboard sharing are off. Pause preserves memory. Shut Down sends an ACPI request and leaves the guest in control. Wait for Off before closing the guest display. Closing the manager leaves active guests alone.

**New or Import** accepts a trusted installer ISO or a powered-off, standalone QCOW2 or RAW/IMG disk. An ISO gets a 48 GiB sparse disk. Eject it after shutdown. Imports make independent QCOW2 copies and require sufficient free space. Guests use UEFI, Q35, SATA and a virtual VGA display. A BIOS-only installation may require conversion inside the guest. Click CPU or memory to cycle through 2, 4 or 8. Imported guests can opt into user-mode NAT. Check validates a standalone QCOW2 or verifies the kernel and boot archive hashes. It never repairs a disk in place.

**Auto Arc** is off by default. When enabled per guest the worker checks the A380 and audio topology, boot VGA, reset methods, IOMMU membership, VFIO drivers, unsafe settings and group access. Both functions must already be dedicated to VFIO. The app never changes driver bindings, writes to sysfs or detaches the host display. Libvirt receives unmanaged PCI devices. If unavailable, virtual graphics stay active. After an unsuccessful launch the worker checks the UUID before retrying once without the card. A live card assignment and return to the host are unverified.

### On-demand A380 binding

[nautica-arc](nautica-arc) is a separate administrator tool for this ASRock A380 and RTX 5080 workstation. It only takes two **unbound** devices, with empty overrides and isolated IOMMU groups. It refuses to take a card from a native driver or to undo another tool’s bindings. The RTX must remain the boot display. A PCI layout or board change requires a fresh review.

Run these commands from the VM Manager source directory on the host, using a trusted copy. The first and last checks need no administrator access.

```sh
./nautica-arc status
sudo ./nautica-arc attach
./nautica-arc status
```

Check the locked-memory warning first. Run `nautica-arc status` as the desktop user while VM Manager is open. It reads the private libvirt service’s hard limit if available and labels a fallback measurement from the current process. A low limit can stop a VFIO launch even when both devices are bound. The helper never raises it.

Refresh VM Manager. Enable **Auto Arc** for one powered-off machine and start it. Check that VM Manager reports an attached card. The guest still needs its own graphics driver. Binding the card to VFIO alone does not connect it to a running guest.

Shut the guest down and wait for **Off** before releasing the card. Pause keeps the devices open. Until hardware suspend and resume are tested, release the card before putting the host to sleep.

```sh
sudo ./nautica-arc detach
./nautica-arc status
```

The tool loads VFIO modules, sets temporary per-device overrides and grants the invoking desktop account access to the two new group nodes. It takes exclusive group handles before unbinding either device. If interrupted, stop the VM and repeat detach from the same account. It keeps a recovery record under /run while work remains. It leaves kernel modules loaded and makes no changes to boot options, permanent permissions, driver blacklists or sleep policy.

The simulated checks run with `python3 -IB Tests/arc_switch.py`. For a kernel test, run `python3 -IB Tests/arc_vm.py "$native" "$hardware" "$runtime"` with the Native source checkout, the corresponding private hardware build directory containing signed modules, and the QEMU runtime. The disposable KVM guest uses a virtual Intel IOMMU and two PCI test devices in place of the physical board. It exercises the helper’s VFIO operations, account access, busy refusal, failure recovery and a second cycle. It cannot verify physical reset, display output or host sleep.

### Reproduce the locked-memory failure

For nested Intel KVM, point `helpers` to VM Manager’s `Contents/Helpers` and `uefi` to the Nautica UEFI directory with the code and blank variables files. Run as an ordinary user. The outer VM needs 6656 MiB of RAM. Neither VM has a network interface, a disk or access to the physical card.

```sh
python3 -IB Tests/arc_vm.py "$native" "$hardware" "$runtime" --nested "$helpers" "$uefi"
```

With libvirt 12.10.0, QEMU 11.2.0 and this 4 GiB Q35 guest, the no-device control boots at an 8 MiB hard limit. With VFIO, libvirt requests 5120 MiB before starting QEMU. A 5119 MiB ceiling fails. The fixture raises only the disposable service’s hard limit for domain creation, restores 8 MiB while paused and verifies that detach is refused. It interrupts one diskless start, then boots Linux twice and checks for both devices and an assigned 8 GiB PCI region. It finally repeats the low-limit failure. This is a measured launch requirement for this profile. Other VM configurations can differ.

The kernel’s last power-down message can precede device release. If libvirt still shows a running domain, the test queries QEMU’s status and waits for the transient domain to disappear. After each attempt the desktop account must be able to reserve both groups again.

## How it works

The Swift window adapts the machine list, selection, run, pause, resume and shutdown workflows in virt-manager 5.1.0, especially virtManager/manager.py and vmmenu.py. The Rust worker uses the libvirt C API. See [Credits](Credits) for attribution. The app uses QEMU’s existing GTK guest display on Wayland. It manages its own unprivileged libvirt session. It does not adopt system domains or require a system daemon. Remote connections, live migration, snapshots, SPICE and Windows TPM provisioning are outside this version.

The session service uses the packaged distribution binaries in a private read-only overlay on /usr. The overlay supplies the distribution CPU maps and helper paths. It is not a security boundary for untrusted images. No service is installed. Every refresh opens a fresh connection and starts the service if absent. Active transient domains are rediscovered by UUID. The service exits after 45 idle seconds without a client or guest. Definitions, independent disks, EFI variables and logs live in `~/.local/share/nautica-vm`. Missing EFI variables are initialized from the packaged template. Damaged disks and existing firmware state are left for review. The app does not restart a guest after a crash.

## Reproduce

Use the Arch packages pinned by the build script from a verified package cache, a local QEMU 11.2.0 runtime with its loader, libraries, GTK module and OVMF, the Pacific SDK, librsvg, Rust 2024, Cargo with the locked crates available offline, coreutils and bubblewrap. The two upstream Python packages are the reference for the port. The installed app runs Swift and the Rust libvirt client. Keep build caches and generated bundles out of Git.

```sh
vm-manager/build "$cache" "$runtime" "$stage"
swiftc vm-manager/Layout.swift vm-manager/Tests/layout.swift -o "$stage/layout"
"$stage/layout"
python3 -IB vm-manager/Tests/register.py
python3 -IB vm-manager/Tests/dashboard.py "$stage/Nautica VM Manager.app" "$stage/screenshots"
python3 -IB vm-manager/Tests/lifecycle.py "$stage/Nautica VM Manager.app/Contents/Helpers" "$trial"
```

Set PACIFIC_KIT to a full Desktop checkout for the dashboard test with Pacific Pilot and a fresh screenshot directory. It uses temporary desktops for both appearances and checks keyboard selection, pointer input and cancellation. The lifecycle test uses a private temporary home and service. It checks daemon loss with a paused guest, reconnect, duplicate start rejection, shutdown, disk conversion and an actual EFI boot of an imported copy. The build checks seat selection and tests Arc with a synthetic PCI tree. Neither test requires a real passthrough device.
