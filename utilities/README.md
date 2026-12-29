# Swift utilities for Nautica OS

The five standalone apps use Pacific SwiftUI and AppKit. The source property lists provide release, developer, build number and credits for both the bundles and About. The apps keep their own launchers. Installing them does not change existing URL handlers, file defaults, account access or package selections.

## Review old software

Legacy App Removal compares pacman records with application entries, executable paths, the active process list and selected local configuration and launch files. UI means a package ships a nonterminal application entry. CLI means it has an entry in /usr/bin without a graphical launcher. This counts packages, including packages which ship more than one program. Local tools and launchers help detect use and never enter a removal transaction.

Review is a small allowlist of potential overlaps. A package must be explicit, indexed, free of required and optional dependents, without installation scripts or protected system files, and eligible for a single package transaction. The matching package archive and signature must still be present in the local cache. The scan checks the archive identity. It does not independently verify the signature or guarantee recovery. Keep and Hold are excluded. A static check cannot rule out references in every script, alias, project, login environment or user habit. Review workflows before deciding.

Start with the empty selection. Add an item, inspect Plan, then save a script. Export audit saves the complete package table. A saved script runs as a preview under bash. Only a deliberate `--remove` in a terminal asks for each package name, reruns the live checks and requests a single interactive `pacman -R` through sudo. Press Enter at the name prompt to skip. There is no recursive dependency cleanup. Recheck after updates. Removing one app cannot be undone by this tool. The cache is subject to eviction. To restore a package, review and reinstall the matching signed archive with the normal package manager.

When Native isolates the window, it may show an account-local snapshot from the build instead. Snapshot export and live operations are disabled. Snapshots contain package records and counts only. None are committed.

## Other tools

- Archive uses libarchive to list and extract regular files and directories. Use Open, a drop or Open With. Create a new ZIP or tar.gz from siblings. Existing destinations, links, encrypted entries, device files, parent paths and duplicates are refused. Limits are 4 GiB unpacked and 50,000 items. Keep File Roller for other workflows.
- Passwords and Keys Swift lists labels on request. Reveal loads one unlocked text password for twelve seconds. The app can create and update its own entries through libsecret. It never writes passwords to disk or the clipboard itself. Password input travels to the helper over a pipe. The public key screen shows SSH .pub fingerprints and OpenPGP fingerprints from a local public keybox. Continue using the original tools for unlocking, certificates, deletion, private keys and key administration.
- Claude Swift is an independent client. See [ChatGPT Swift](../chatgpt-swift) for the WebKit version of the other client. Each starts at its service home. The Swift toolbar shows the current site, navigation, a new chat action and a shortcut to the service in a browser. Account login and challenges are controlled by the sites. These clients do not replace desktop agents, deep links, connected sign-in popups, attachments, downloads or voice. The private PacificWeb variant adapts Tern’s software frame and HTTPS navigation changes to this checkout. It retains Chromium sandboxing. System PacificWeb and Tern are unchanged.

Native can withhold access to the account, package files and the nested namespace Chromium requires. The web windows check this before starting Chromium. Account mode grants broad file and service access until logout. Review this separately in Settings → General → Applications. No app changes its own grant. In an isolated home a file saved there may be visible only inside that app.

## Build and verify

Run in this folder with the matching Pacific Swift installation, libarchive, libsecret development headers, librsvg, CEF with its C++ sources and the desktop build tools. Build outputs and tests stay under .build. The independent Adaptive Engine is in ../adaptive.

```sh
python3 -IB build.py
.build/check-plan --report .build
python3 -IB build.py Review
swiftc Shared/Command.swift Review/Audit.swift Review/Plan.swift Tests/Gates.swift -o .build/gates
.build/gates .build/Inventory.json
python3 -IB Tests/archive.py
bash Tests/secrets.sh
python3 -IB Tests/interact.py
python3 -IB Tests/windows.py stage
```

The optional report step produces a machine-specific snapshot, a TSV inventory and a preview script containing all current candidates. Keep those files private. The last two tests use disposable Pacific Pilot desktops. The web checks contact the public service pages without credentials. Inspect the pictures in .build. For the installed copies, pass the Applications directory to both desktop tests in place of stage. Run the saved preview with bash from the same account as the installed bundle.
