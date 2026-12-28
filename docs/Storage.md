# Storage and boot media

In **System Settings → General → Customize Settings**, choose which pages appear in the sidebar and General. Hiding a page removes it and its children from Settings search and Spotlight. Direct links still work. General stays available so **Show All Pages** can restore the list. These choices only change visibility. They preserve preferences, services and permissions.

Open **System Settings → General → Storage**. The usage bar describes the home volume. Only **Unallocated** in a disk map represents space available for a new partition. The small regions in a map have a minimum display width. Use the numbers for exact sizes.

Use **Customize** to show or hide **Disks & Partitions** and **Create Boot USB** independently. A hidden tool also loses its Storage search terms in Settings and Spotlight. Hiding a tool leaves the data and any pending operation alone.

## Create a boot USB

1. Back up the stick. Disconnect other removable drives. Writing replaces the entire selected USB, including all its partitions.
2. Use a whole bootable disk image or hybrid ISO from a trusted source. The local Nautica installer goes in `~/Projects/NauticaOS/Installers/USB`. Other locations are Downloads, Desktop, Documents and ISO in your home folder. Place files directly in the folder. Supported suffixes are `.img`, `.raw`, `.dd`, `.bin` and `.iso`, optionally followed by `.xz`, `.gz`, `.bz2` or `.zst`. Allow room for a temporary uncompressed copy and 2 GiB of free space. The image limit is 64 GiB.
3. Choose **Create Boot USB → Inspect**. Compare SHA-256 with the publisher’s record. An adjacent `image.img.sha256` can contain the single expected digest for the download or the expanded image. The displayed hash is for the expanded image. A matching sidecar alone cannot establish who supplied the file. Nautica Setup 1.3.0 has a pinned [release digest](https://github.com/chromedome77/nautica-linux-setup/blob/main/releases/1.3.0-usb.sha256).
4. Connect a spare removable USB stick and choose **Rescan**. Use **Unmount** if offered. Use a blank stick or one ordinary FAT or exFAT data partition. Existing boot media, protected or ambiguous layouts and fixed disks can be rejected, including during the final administrator check. Choose **Review** only for the device whose model, capacity and device name you verified.
5. Type the displayed phrase, verify the backup, then request administrator approval. Return cancels the red warning. Leave the computer powered and the stick connected until read-back verification finishes. If verification fails, assume the stick contains a partial image.
6. Use the computer’s one-time boot menu. A byte match confirms the copy. Firmware support and bootability still depend on the image and hardware. For the [Nautica installer preview](https://github.com/chromedome77/nautica-linux-setup/blob/main/arch/README.md), use a compatible x86-64 UEFI test computer and an 8 GB or larger stick. Stop at the drive selection screen to test booting. Installing the preview requires a separate blank drive and uses the entire drive.

An optical-only installer, including many Windows ISOs, requires the publisher’s USB preparation method. Ask AI can explain the detected format and precautions. It receives a question with a format and verification category. No disk paths, labels, checksums or image contents are included in that question. It has no approval role.

## Disks & Partitions

Open a drive row to inspect it. Select a map segment or list item. Supported data disks use standard GPT with 512-byte logical sectors, whole-MiB alignment, and plain ext4, exFAT or unformatted data partitions. Changes are reviewed one at a time. Rename changes the GPT name. Create reserves space and Format writes a filesystem. Resize works on ext4 or unformatted space. A move can take a long time. Power loss can cause permanent data loss.

Startup, EFI, boot, recovery, other system indicators, protected flags, complex storage and unrecognized layouts block partition writes across a drive. Some risks can only be detected after approval. A blocked disk has no override here. Keep a separate recovery environment and a verified backup for system work. These safeguards apply to the new Storage tools. Other programs have their own policies.

## Integration and checks

The [catalog](../native/Swift/Settings/SettingsModules.swift) derives optional pages from [panes.plist](../native/panes.plist) and [navigation](../native/Swift/Settings/SettingsNavigation.swift). A new sidebar page joins the picker automatically. A removed page leaves no empty section. The [module registry](../native/Swift/Settings/SettingsModules.swift) owns optional search terms and preference keys. The desktop loads the keys from PreferenceDefaults. [Storage](../native/Swift/Settings/System/Storage.swift) and [Boot USB](../native/Swift/Settings/System/BootUSB.swift) keep separate state and private channels. The writer and partition helper repeat policy checks after Pacific Admin approval. No capability to run arbitrary commands or pass a disk path is exposed through Settings.

Run the Native build and service tests. Use `python3 -IB native/tests/settings_modules.py /path/to/Desktop /path/to/Native /path/to/evidence` to exercise the switches in an isolated desktop. The storage and boot media unit suites use synthetic records and memory buffers. For full-device tests use a disposable offline VM with no physical disk passthrough. Verify file contents across shrink, grow and move. Check mount, boot-directory and EFI refusals. Test a blank virtual removable USB and a single FAT32 partition, compare the expanded image bytes after writing, then attach the copy read-only to a new UEFI VM and verify cancellation on a partitioned test target.
