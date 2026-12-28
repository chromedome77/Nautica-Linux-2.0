# Nautica UEFI 1.0.0 · build 1

User 0101 + Codex · x86-64 QEMU Q35 · TianoCore EDK II / OVMF edk2-stable202611

This is virtual firmware. **Never flash these images onto a physical motherboard.** Keep the preview private. The two RAM trial disks include the local workstation build. No host volumes, network interface, shared clipboard, hardware passthrough or system boot entries are used.

## Start the preview

Run `./Start` in the built folder to enter setup. `./Start --boot` follows the saved order. With the countdown enabled, F2 or Delete opens setup, and Enter skips the remaining time. The splash uses the chosen accent. Use the guest login code for the existing Hardware-7.3.11-nautica RAM trial in Nautica VM Manager. Ctrl+Alt+G releases captured input.

- Use the pointer or Left / Right to select a tab. Up / Down selects a row. Enter activates it. F1 shows the shortcuts.
- **Boot** lists active UEFI boot entries. The first disk is the main Nautica RAM session, the other is LTS. Enter boots the selected entry once. Use + / - to move it, then F10 and Enter to save and continue. A one-time launch with pending edits asks before discarding them. Hold Space when systemd-boot starts to see the console alternatives.
- **Overview** controls the countdown (0–10 seconds), accent, clock and initial setup tab. Zero skips the countdown. Open setup with Start to recover.
- **Security** reads the VM's Secure Boot state, PK, KEK, db, dbx and TPM 2.0 presence. F7 opens the standard EDK II menus, including Device Manager → Secure Boot Configuration and Boot Maintenance Manager. The supplied variable template has no enrolled keys. The preview uses unsigned files, enforcement is off and no TPM is attached. Keep a backup before changing keys.
- **Tools** checks two patterns in 16 MiB of newly allocated RAM and reads the first and last block of each present disk. These are spot checks. You can refresh the hardware report, restart or shut down this VM.
- **Profiles** has three slots. Capture and load quick settings, resource choices and boot order. Only matching Boot numbers are restored. Security keys stay separate. F9 restores quick and resource defaults while keeping the boot order and profiles. F10 reviews and saves. Esc cancels or leaves without writing changes.
- **Tuning** sets 2, 4 or 8 virtual CPUs and 3, 4, 6 or 8 GiB of RAM. Save with F10, power off the guest, then run Start again. The bundled launcher applies the choices before QEMU starts. A warm reset retains the active hardware. Other hypervisors manage their own resources. One-launch overrides include `./Start --cpus 4 --memory 4096`.

The launcher uses the existing Pacific Arch Desktop VM runtime, or pass `--runtime PATH`. It checks image hashes on each launch. Use `sha256sum -c SHA256SUMS` to verify the complete set. The first launch copies the template to `State/nvram.fd`. With the VM stopped, `./Start --reset` archives that file under State and starts fresh. To undo the preview, stop it and move the folder aside.

## Firmware files

| File | Use |
| --- | --- |
| `OVMF_CODE.4m.fd` | Read-only code, 3,653,632 bytes. Use this file for the optional Firmware Lab B slot. |
| `OVMF_VARS.4m.fd` | Blank 540,672-byte template. Give each machine a separate writable copy. |
| `Nautica.rom` | Combined 4 MiB pflash image in physical address order, variables followed by code. Use the split pair for the launcher. |
| `NauticaSetup.efi` | Extracted embedded X64 setup application for this OVMF build. It relies on EDK II protocols. |
| `NAUTICA.img`, `NAUTICA-LTS.img` | Independent, read-only GPT/EFI boot disks with systemd-boot, main and LTS kernels and RAM archives. |

For integration use Q35 with SMM, protected pflash, a 1280×800 GOP mode and a virtio tablet for pointer input. The launcher sets `opt/org.nautica/Setup` through fw_cfg to enter setup directly. To let saved priority control startup, avoid bootindex overrides and direct kernel boot. Firmware Lab intentionally uses a separate disposable template and boots its own probe. The graphical setup falls back to the standard firmware UI without a compatible GOP mode.

## Build and check

Use a dedicated disposable checkout of [EDK II](https://github.com/tianocore/edk2/tree/edk2-stable202611) at `556dcfb466e9f05affeaff881d738807f8156d3c`. The overlay replaces specific files in that checkout. Install the Arch GCC, EDK II build prerequisites, NASM, iasl, Python, Pillow, Inter TTC, systemd-boot, dosfstools, util-linux and mtools. Supply the private workstation trial created with `boot/hardware/image.py`. From the Native source tree run the following commands with fresh output paths.

```sh
git -C "$edk" submodule update --init --depth 1 --jobs 7
boot/firmware/build "$edk" "$trial" "$output"
python3 -IB boot/firmware/check.py "$output" "$proof" --lab "$lab"
```

The check uses temporary writable variables and the supplied QEMU runtime. The optional lab path is the installed Firmware-Lab directory. It runs the isolated probe without staging a slot. Keep launch state, images, proof and data private. The build includes TianoCore and contributor code, OpenSSL, Inter by Rasmus Andersson and contributors, systemd-boot, Linux and components from the workstation trial. See the license files and the original trial inventory.
