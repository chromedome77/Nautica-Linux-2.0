<p align="center"><img src="Icon.svg" width="72" alt="Package Monitor"></p>

# Package Monitor

Inspect an Arch Linux upgrade before approving it. Search installed packages, see which programs depend on them and compare a proposed change with earlier observations on this computer.

**Open Package Monitor in Applications** on an installed system. For a source build on Nautica OS, run these commands from the package-monitor directory with the dependencies below in place.

```sh
out=$(mktemp -d)
./build "$out"
python3 -IB Tests/check.py "$out/Package Monitor.app"
pacific open "$out/Package Monitor.app"
```

![Pending dependency selected with package purpose and integrity checks](Images/overview.png)

*The sample plan explains why a font library requests an SVG renderer.*

## Review a change

- **Check Now** refreshes stable Arch indexes in private storage, reads the upgrade plan including new dependencies and examines installed files. While it works you can keep browsing the last report. A local preview is available before the first scan.
- **Installed** covers the pacman database, including local builds. **Review** collects changes worth investigating. **CVEs** lists related entries, including possible product matches and updates that reach a listed fix. Select **Security** for links. Package base matches can cover several split packages. A product name alone cannot establish exposure.
- **Config** checks standard pacman, makepkg, mirror and hook files, three package tools and the effective repository rules. It checks permissions, policy and fingerprints without executing configuration scripts. Direct includes under the standard package directory are followed. Other includes need manual review.
- **Changes** shows revisions from local SQLite history. Look for a changed repository, preferred mirror, packager, source package, version rollback or a different hash at the same version. Pacman may use another mirror. An installed package does not retain proof of the exact server that supplied it.
- **Source & build** compares listed dependencies with this computer using pacman. Review the linked packaging project and select the right version. Installed dependencies alone do not guarantee that a build will succeed.

![Build view showing missing dependencies and the source project](Images/build.png)

*Source & build lists the missing tools for the selected package.*

## Approving an upgrade

**Verify Archives** checks the hashes, trusted OpenPGP signatures and embedded identities of pending archive files. Missing files may be fetched from the fixed Arch mirror for plans up to 256 MiB and discarded after verification. This reveals requested packages to the mirror. **Review & Install** requires a complete, verified plan less than 15 minutes old with no priority alerts. It compares fresh versions, sizes, repository names, hashes, installed versions and configuration before opening Pacific Admin in a terminal. Pacman performs a full system upgrade and asks for the final decision. Decline if the refreshed transaction differs. The monitor never answers the terminal prompt.

Checks run as the current account. No installation runs on a timer. To enable weekly checks on an installed copy in Applications, run `./schedule` as that user. The timer runs Monday at 10 a.m. local time and catches up after a missed run. To stop it, use `systemctl --user disable --now nautica-package-monitor.timer`. The service sends a local notification. Reopen the app to see a new scheduled report.

## Evidence and limits

The [Arch tracker](https://security.archlinux.org/), [CISA KEV](https://github.com/cisagov/kev-data), [Arch news](https://archlinux.org/feeds/) and official mirror are queried over HTTPS. Checks match records locally. Missing sources are displayed. Feed coverage, upstream version ranges and news title matching can be incomplete. Product-only alerts can refer to older versions or unrelated products. File checks report selected content, type, missing-file and access findings from pacman. Configuration backups, ownership and timestamps are not part of this comparison. The first scan establishes an observation, not a trusted baseline. A valid signature alone cannot rule out a compromised maintainer.

Reports and previous revisions stay under `~/.local/state/nautica-package-monitor/history.sqlite3`. They are private to the account and are not tamper-proof. The app does not store raw configuration files or mirror credentials. There is no remote AI service.

## Offline build and tests

Use Pacific Swift and AppKit, the sibling sdk/PacificApp package, Rust with Cargo, C++20, SQLite, libxml2 with XML_PARSE_NO_XXE, libalpm, rsvg-convert, Python and bash. Runtime tools include pacman, pacman-conf, curl, GnuPG, sha256sum and notify-send. Interactive upgrades use foot and Pacific Admin. `./check test` runs the helper tests. The build uses the locked Cargo cache or a vendor directory created from Core/Cargo.lock. Populate a new cache once with `cargo fetch --locked --manifest-path Core/Cargo.toml`. The separately retained offline source archive includes the dependency sources and a rebuild script.

After a scan, `python3 -IB Tests/proof.py` checks the SQLite report. Add `--verified` to require all pending archives and live feeds. These tests cannot approve updates.

Version 1.0.0 (build 1) by User 0101 + Codex. The icon adapts Nautica’s dark pastel letter artwork. Credits to Arch Linux, the pacman and GnuPG teams, CISA, SQLite, libxml2, PacificApp and the authors of the Rust dependencies listed in Core/Cargo.lock. Their respective licenses apply.
