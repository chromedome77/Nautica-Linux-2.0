<p align="center"><img src="Icon.svg" width="72" alt="Package Monitor"></p>

# Package Monitor

Find out why a package is installed, what a full Arch Linux upgrade supplies and which requirements apply only to rebuilding. Inspect signed archives and compare them with their tagged recipes before approving a change.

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
- **Affected apps** runs a print-only pacman preview for the installed version. It lists packages that would go if removal included dependents, highlights selected system and login components, and shows direct applications and indirect paths through other packages. Optional features are listed separately. It reads visible desktop launchers in package file lists. A package may own several launchers. Manually installed apps or plugins can be missed. **Why needed?** explains new packages. Follow a dependent to its own entry. Required, optional, explicitly installed and newly requested packages have distinct explanations. Direct dependencies come from pacman, including virtual providers.
- **Source & build** checks installed requirements with pacman and matches missing runtime constraints to the planned packages and their versioned provides. Unresolved runtime needs get priority. A missing compiler or test dependency is relevant to building locally. The **Rebuild plan** window lists those separately and links to the versioned recipe and clean reproduction instructions. The dependency check alone cannot guarantee a successful build.
- **Cleanup** recommends a manual review only for dependency installs with no required or optional users. A complete file scan, fresh plan, advisory coverage, a pacman orphan check and a single-package removal preview are required. Packages with warnings, pending uses, selected critical names or sensitive system paths are excluded. Check scripts, plugins and local software first. This view cannot remove packages.
- **Inspect Section** opens a separate window tied to the current entry and tab. Compare an installed version with a pending one, inspect configuration policy, follow advisory links or copy a report. Multiple windows can stay open during a review.

![Build view showing missing dependencies and the source project](Images/build.png)

*The rebuild checklist separates source requirements from the compiled package.*

## Approving an upgrade

**Verify Archives** checks the hashes, trusted OpenPGP signatures and embedded identities of pending archive files. Missing files may be fetched from the fixed Arch mirror for plans up to 256 MiB and discarded after verification. The mirror sees package requests. Up to 64 source tags are requested from Arch GitLab. The inspector compares their PKGBUILD hashes with the signed .BUILDINFO record, lists paths added and removed, and highlights install scripts, hooks and selected system configuration paths. A tag mismatch blocks approval. A missing tag leaves the recipe unconfirmed. No recipe runs during a check. The file comparison covers names, not byte equality. **Review & Install** requires a complete, verified plan less than 15 minutes old with no priority alerts. It compares fresh versions, sizes, repository names, hashes, installed versions and configuration before opening Pacific Admin in a terminal. Pacman performs a full system upgrade and asks for the final decision. Decline if the refreshed transaction differs. The monitor never answers the terminal prompt.

Checks run as the current account. No installation runs on a timer. To enable weekly checks on an installed copy in Applications, run `./schedule` as that user. The timer runs Monday at 10 a.m. local time and catches up after a missed run. To stop it, use `systemctl --user disable --now nautica-package-monitor.timer`. The service sends a local notification. Reopen the app to see a new scheduled report.

## Signing a reviewed repack

Use the bundled `Contents/Helpers/repack` command or its local `nautica-repack` link. The first build needs an owner-only directory at `~/.config/nautica-package-monitor` with a private `repackager` file containing a single display name and email in makepkg format. These details will appear in signed packages. The first build opens GnuPG to create a dedicated signing key. Protect it with a passphrase and back up the key and fingerprint separately. This key is kept separate from pacman’s trust settings.

For a trusted recipe you have reviewed, give the repack a distinct release, then run `nautica-repack build` in its directory. This runs makepkg as your user and signs the outputs. Recipes execute arbitrary code with your account’s access. Use an isolated builder for unfamiliar source and sign only reviewed results with `nautica-repack sign FILE`. The tool rejects a different packager identity or an existing signature. Check with `nautica-repack verify FILE`. No package is installed.

Build outputs stay in `~/.local/state/nautica-package-monitor/repacked`. Keep the archive and its detached signature together. For installed packages claiming the configured identity, the monitor checks the retained archive against the pinned signing fingerprint, package identity and the installed file manifest. A missing or mismatched proof gets priority review. A local signature establishes provenance within this account. A compromised account could alter both code and local trust records.

## Evidence and limits

The [Arch tracker](https://security.archlinux.org/), [CISA KEV](https://github.com/cisagov/kev-data), [Arch news](https://archlinux.org/feeds/) and official mirror are queried over HTTPS. Checks match records locally. Missing sources are displayed. Feed coverage, upstream version ranges and news title matching can be incomplete. Product-only alerts can refer to older versions or unrelated products. File checks report selected content, type, missing-file and access findings from pacman. Configuration backups, ownership and timestamps are not part of this comparison. The first scan establishes an observation, not a trusted baseline. A valid signature alone cannot rule out a compromised maintainer.

Reports and previous revisions stay under `~/.local/state/nautica-package-monitor/history.sqlite3`. They are private to the account and are not tamper-proof. The app does not store raw configuration files or mirror credentials. There is no remote AI service.

## Offline build and tests

Use Pacific Swift and AppKit, the sibling sdk/PacificApp package, Rust with Cargo, C++20, SQLite, libxml2 with XML_PARSE_NO_XXE, libalpm, rsvg-convert, Python and bash. Runtime tools include bsdtar, pacman, pacman-conf, curl, GnuPG, sha256sum and notify-send. Interactive upgrades use foot and Pacific Admin. `./check test` runs the helper tests. The build uses the locked Cargo cache or a vendor directory created from Core/Cargo.lock. Populate a new cache once with `cargo fetch --locked --manifest-path Core/Cargo.toml`. The separately retained offline source archive includes the dependency sources and a rebuild script.

After a scan, `python3 -IB Tests/proof.py` checks the SQLite report. Add `--verified` to require all pending archives and live feeds. Use `Tests/repack.sh ./repack` to build a tiny local fixture and test tamper rejection using an isolated, disposable GnuPG key. These tests cannot approve updates.

Version 1.1.0 (build 2) by User 0101 + Codex. The icon adapts Nautica’s dark pastel letter artwork. Credits to Arch Linux, the pacman and GnuPG teams, CISA, SQLite, libxml2, PacificApp and the authors of the Rust dependencies listed in Core/Cargo.lock. Their respective licenses apply.
