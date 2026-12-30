# Install Nautica now or at the next boot

## Install now with progress

Run `./nautica_setup.sh --now` from the kit directory for a system login with your existing account. This is also the recovery path if you missed the 90-second guided prompt. Setup shows six steps in a terminal, verifies the image, asks for sudo locally, adds Nautica and SOS to GRUB, installs any missing lock packages, and checks the registered login session. The default boot entry stays unchanged. There is no restart or extra administrator account. On an existing installation, Setup runs the repair below.

When verification succeeds, save your work and sign out. In Pacific Login, click the desktop name below the password field or press Tab. Choose **Nautica Desktop** and sign in as usual. Pacific Login remembers your last successful choice. Choose **Pacific-Native** there to switch back.

Check the installed system session at any time with `./nautica_setup.sh verify-system`. This check needs no sudo. If a previous installation is still queued, inspect it with `./nautica_setup.sh status` before deciding whether to cancel it.

## Repair an installed desktop

Run `./nautica_setup.sh --now` as your regular Fedora user in a terminal. The repair checks the installed login and windowed copies, replaces only known files from this release, and verifies the result. It preserves local edits by stopping on an unexpected file. Sudo handles the system files and Pacific Login. No reboot or display manager restart is required. Save your work, close any Nautica window and sign out of a running Nautica session before testing the next session.

Pacific Login shows **Nautica Desktop** first and remembers the desktop each person last selected. The installer upgrades the local Pacific Login 0.1.0-1 RPM only where that manager is active. Other session choosers can still show **Nautica Linux 2.0**. The GRUB titles stay the same.

### Terminal spacing

The repair includes regular and bold JetBrains Mono for the terminal grid. The fonts live inside Nautica. Desktop text and the terminal zoom setting stay unchanged. Start a new Nautica session to load the new renderer. Opening another tab in a running session uses the previous renderer.

### Files and networking

* **Account** gives a verified Linux app the files, browser profile, session services and network available to your Fedora user. This includes private files that user can read. Use this level only for trusted apps. Your groups, ACLs, mount permissions, firewall and SELinux policy still apply. A standard user can write to their home and writable shares. System files and other users’ private homes stay protected. Administrative changes require ordinary Fedora authorization.
* Terminal starts in your Fedora home unless you opened a folder. Run `codex` or `claude` there to use your own CLI installation and configuration. Nautica does not install either CLI or change its approval settings. The built-in adviser keeps its separate read-only restrictions. Browser security settings stay in effect.
* New installations default to Account for verified Linux launchers. A repair enables the default for the invoking user unless they disabled it. Windows programs, copied launchers and unverified entries keep the previous policy. Safe mode skips these defaults. Finder and the desktop keep their data in `~/.local/share/nautica-linux-2.0/home`.
* Under **Settings → App Access**, choose **Isolated** for private storage without networking or **Network** for private storage with networking. Quit and reopen the app. Saved restrictions take precedence over the defaults. To check the rollout run `./nautica_setup.sh access-status`. To switch off the defaults run `./nautica_setup.sh access-off`. To enable them again run `./nautica_setup.sh access`. Restart Nautica after either change. These commands preserve per-app choices.

The repair also restores window tracking for the Dock, app switcher and overview. It applies a compatibility fix to Nautica’s own copy of Fedora’s PyWayland 0.4.17 after extracting the signed package. The system Python installation is unchanged.

Nautica brokers that disable core dumps now also use [Linux memory deny write/execute](https://man7.org/linux/man-pages/man2/PR_SET_MDWE.2const.html). They reject writable executable memory and attempts to add execution to non-executable pages. The restriction stays with the broker so separate browser engines and developer runtimes can use their own just-in-time compilers. These safeguards reduce risk. They cannot guarantee memory safety in native or third-party programs.

## Schedule an installation

Run this in a local terminal as your regular user. Keep the full `Dist` directory together when copying to another Fedora computer.

```bash
# Start in the assembled kit directory.
./nautica_setup.sh
```

Nautica Setup displays the operating system, architecture, firmware, login manager, processor, graphics, memory and available space. It uses PacificWidgets on Pacific, KDialog when available on KDE, and Zenity or GTK 4 on other desktops. The console works without a display server. No hardware information is uploaded.

Choose **Check only** to inspect the offline kit and local prerequisites. It stages the files temporarily. The privileged GRUB check only runs when scheduling an installation.

## Choose how to install

| Option | What to expect |
| --- | --- |
| **Guided installation** | On the first boot press **I** and Enter to install. Pressing Enter alone or waiting 90 seconds skips setup and continues into Fedora. Look for a skip message in the service journal. You can run `./nautica_setup.sh --now` after signing in. |
| **Automatic installation** | Save the private owner code displayed in the terminal. Setup installs the desktop at boot and then offers account onboarding. No choice is required to complete the desktop installation. |
| **Check only** | No boot, package or account changes. |

Both installation choices use sudo in the terminal. DNF may offer to install missing system prerequisites now. Read the proposed transaction. The offline kit can supply the Nautica runtime and three signed screen-lock packages. Existing Fedora, Pacific and rescue options remain available. The installer adds a Wayland session to an existing Fedora 45 x86_64 system. It does not partition disks, install a base operating system, switch display managers or reboot by itself.

**Restart when ready.** The scheduled GRUB choice is **Nautica Linux 2.0 - Install**. The setup service runs on the first virtual console before the sign-in screen. After installation, select **Nautica Desktop** in Pacific Login or **Nautica Linux 2.0** in other choosers. Your previous desktop remains available. On a machine without a graphical login manager, sign in on a local text console and run `/opt/nautica-linux-2.0/start-session`.

## Automatic onboarding

1. Enter `admin` for both welcome fields in the local setup guide.
2. Enter the one-time owner code displayed when you queued setup.
3. Choose a new password of at least 12 characters and repeat it. The installer checks its strength before creating the account and only grants wheel membership after setting the password.

The welcome pair has no Fedora login or sudo access. Only a digest of the random owner code is retained while onboarding is pending. Nothing sets a shared operating-system password. An existing admin account, group or home blocks automatic mode. Use guided mode in that case.

A blank answer or idle timeout returns to your existing login. To finish later, sign in as an existing administrator and run `./nautica_setup.sh finish`. Sudo verifies your identity in place of the owner code. If account provisioning itself is interrupted, inspect the account before retrying. A partially created account can be expired and will be preserved.

## Console and command shell

Use `./nautica_setup.sh --cli` to open the keyboard menu. Navigate with arrows or J and K, press Enter to select, R for the REPL and Q to quit. Try the REPL for quick checks and recovery.

```bash
./nautica_setup.sh --repl
```

```text
help
check
access-status
verify-system
status
menu
quit
```

The command shell accepts only named operations. It does not evaluate arbitrary shell input or save a command history.

| Command after `./nautica_setup.sh` | Purpose |
| --- | --- |
| `--specs` | Print the local hardware report. |
| `--now` | Install or repair a login session directly with progress. Use `now` in the REPL. |
| `verify-system` | Verify the installed system session and check Pacific Login when active. |
| `--interactive` | Schedule guided installation. |
| `--auto` | Schedule unattended installation with account onboarding. |
| `status` | Inspect the current job and next-boot selection. |
| `cancel` | Cancel a queued or failed job. It preserves modified entries and installed desktops. |
| `finish` | Resume unfinished account setup from a terminal. |
| `refresh` | Update both Nautica entries from the current Fedora default after a kernel change. |
| `verify` and `test` | Check the separate per-user windowed installation. |

## SOS and recovery

Open the GRUB menu at startup and select **Nautica SOS - Fedora text login**. If the menu is hidden, try Esc at startup. SOS requests the text target and masks the installer for that boot. Use your existing Fedora credentials. It provides no automatic root shell. If you already used SOS, you can choose **Nautica Linux 2.0 - Install** on a subsequent boot or cancel the pending job.

```bash
# Start in the assembled kit directory.
./nautica_setup.sh status
sudo journalctl -b -u nautica-firstboot.service
./nautica_setup.sh cancel
```

Use `-b -1` to inspect the previous boot. An interrupted setup is never automatically retried. If the machine fails before Linux starts, use an original Fedora or rescue entry. The Nautica entries share the Fedora kernel and initramfs. Run `refresh` **after kernel updates** while the existing entries are still available. Setup preserves Fedora's saved default and refuses to displace another pending one-time selection. Cancellation keeps any Fedora prerequisites already installed.

## Implementation and scope

* The installer copies the chosen [Fedora BLS entry](https://fedoraproject.org/wiki/Changes/BootLoaderSpecByDefault) into two separate files under `/boot/loader/entries`. It changes the one-time choice in GRUB's environment. It never rewrites `grub.cfg` or EFI executables. A custom BLS directory, a rescue default, an unidentifiable kernel or unreadable boot configuration stops scheduling.
* Only the Install entry requests `nautica-firstboot.service`. The worker consumes the pending marker once and converts that entry to a regular boot before installation. SOS uses [systemd's runtime mask](https://www.freedesktop.org/software/systemd/man/256/systemd-debug-generator.html).
* The boot worker lives at `/usr/local/libexec/nautica-firstboot.py`. The unit lives under `/etc/systemd/system`. Root owns the staged image and job state in `/var/lib/nautica-firstboot`. The worker verifies the image digest before extraction. It registers `/usr/share/wayland-sessions/nautica.desktop` only after deploying under `/opt/nautica-linux-2.0`.
* The windowed and full-session launchers share the same private Nautica home. Avoid opening both at once. Existing applications and optional system-management helpers still depend on what the host supports.
* The display and boot tests use temporary virtual machines and private Wayland displays. Real graphics drivers, login-manager session selection, Secure Boot, SELinux enforcement, physical power management and unlocking after suspend require hardware verification.
