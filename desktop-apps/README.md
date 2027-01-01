# Desktop apps

Roller and Pacific Installer use [PacificApp](../sdk/PacificApp/README.md) for their Swift windows and separate Rust workers for archive and package operations. They leave file associations, package databases, services and application grants unchanged.

Version 1.3.0 build 5 uses a shared Rust archive reader and writer with libarchive. The workers stage output privately and refuse to overwrite an existing destination. Roller explains its Test command and Installer explains Open Package through accessible hints. Both captures show the same controls in version 1.2.0 build 3 with sample files in isolated Native windows. [See the failure tests](#application-runtime-and-failure-tests).

## Roller

[![Roller listing a sample ZIP archive with five entries](../docs/showcase/roller.png)](../docs/showcase/roller.png)

Open an archive or drop one in the window. Search by path and click entries to select them. Selecting a folder includes its descendants. Test reads every entry. Extract writes to a new folder, with no replacement. New creates ZIP, 7z, tar, tar.gz, tar.xz or tar.zst. Archive reading uses libarchive and accepts regular files and directories. Links, traversal, encrypted members, duplicated paths and special files are rejected. Limits are 50,000 entries and 4 GiB unpacked. Extracted files start private and non-executable.

    roller list Notes.zip
    roller test Notes.zip
    roller extract Notes.zip Output FolderA/subfolder
    roller create Notes.tar.zst FolderA FolderB

## Pacific Installer

[![Reviewing the contents of a two-file Debian package in Pacific Installer](../docs/showcase/installer.png)](../docs/showcase/installer.png)

Open a Debian .deb, RPM .rpm or pacman .pkg.tar package. Review the launcher, file list, checksum and available dependency information. Create .ppm preserves the supplied executable. To replace it with your own implementation, choose Local Source, select a single complete Swift, C++ or Rust file, and choose Build. Review the resulting Pacific package before installation. Only install code you trust. Names, build labels and version information come from the package. Checksums identify bytes and detect changes between review and use. They do not authenticate the publisher.

The host command works in the desktop account. Do not use sudo.

    ppm inspect Sample.deb
    ppm build Sample.deb Sample.ppm
    ppm build Sample.deb Rebuilt.ppm MyWindow.swift
    ppm install Rebuilt.ppm

The last command shows the manifest and asks before installation. The GUI sends the reviewed SHA-256 for its install request. An isolated Native window can inspect the selected file and has its own storage. It cannot write to the account's Applications folder. Use the host command with the original input when a host build or installation is needed.

### Scope

- One visible Type=Application launcher, one directly named x86-64 ELF program and a limited resource tree. Paths under usr/bin and opt refer to entries inside the input. No path from the input is installed in the host system tree. Maximum input and unpacked size are each 1 GiB, with at most 20,000 files.
- Simple launchers with an optional file or URL placeholder are accepted. No shell expansion, arbitrary arguments, maintainer scripts, RPM scriptlets, pacman transactions or dependency installs. Unsupported layouts, system content, service files, extra commands in usr/bin, symbolic links and collisions fail closed. A program expecting hardcoded resource paths, a specific runtime or a signature may still need porting. RPM import reads the cpio payload and leaves version and dependency details unknown.
- A source build compiles the explicitly chosen replacement program with a fixed compiler invocation under bubblewrap without networking or the user's home. Use a self-contained source file, with an @main entry point for Swift. Multi-file builds, automatic source translation and projects requiring downloads are outside this format. Only the replacement executable is compiled. The original resource files remain.
- Version 1 .ppm is a zstd-compressed tar with Pacific.json and Files/. The manifest records the desktop entry, executable, version, build method, dependency information and executable SHA-256. Import validates the payload again. Each app gets a fresh bundle under ~/Applications, a receipt in Contents/Resources and a launcher under ~/.local/share/applications. The installer never launches the app. Remove with the normal local-app controls. Existing apps and launchers are never overwritten.

### Build and verification

Run `python3 -IB build.py Roller Installer` with Pacific Swift, Rust 2024, Cargo with the locked crates available offline, libarchive development files, coreutils and librsvg installed. Install the tested bundles with pacific install. Each command above uses its bundle's Contents/Helpers/worker executable, linked into the user's local bin directory as roller or ppm.

    python3 -IB Tests/check.py
    mkdir -p .build/evidence
    python3 -B Tests/rebuild.py .build .build/evidence
    python3 -IB Tests/windows.py .build .build/evidence
    python3 -IB Tests/native.py .build .build/evidence

Run the last two on a private Pacific desktop. The suite generates small synthetic packages, tests installation only in disposable homes, launches the rebuilt SwiftUI example and exercises both apps with a selected input in a Native guest. A minimal RPM with a newc payload exercises the reader. It does not model the dependency graph or signing policy of an RPM distribution.

### Application runtime and failure tests

Both apps use [PacificApp](../sdk/PacificApp/README.md). The build reads the checked-in Info.plist for each app and stages a Swift package with a local dependency on that library. [Tools.swift](Shared/Tools.swift) owns shared worker and file-opening behavior. Each new window owns its own filter, page, operation and command state. The original workers, bundle IDs, document types and installation confirmations remain in place.

After the build and fixture generation above, run `python3 -IB Tests/recovery.py .build .build/evidence`. In each appearance the test selects an archive entry, filters it out, starts Pacific Installer and kills only that test child. It verifies the same Roller process and selection, edits the filter, launches Installer again, and checks for an empty second window. It installs no packages in the desktop account.

Both apps expose their visible operation status through PacificApp. An interrupted worker produces a warning and returns control to the user. Check partial output before retrying a write. No write is retried automatically.

Run `python3 -IB ../tests/semantic_controls.py ../../Native .build` with a built Native checkout to exercise [worker recovery](../tests/semantic_controls.py). The test creates a temporary archive, selects one entry and interrupts a live read-only Test operation. It checks ancestry, executable and arguments before signaling the worker through a process descriptor. It requires a warning in the status bar, the same running Roller process, the original selection and a successful second archive test. It also checks Installer’s initial status. It does not interrupt a package installation.

## Plist Explorer

Version 1.0.1 build 2 uses a single compact toolbar. Open an XML or binary property list or start with an empty dictionary. Expand rows or search by key, type or value. Choose a row, edit its fields and click Apply. Undo restores the last applied edit. Save validates and reads back the encoded document before replacing the original. Save As requires a new filename and is also available when Native grants read-only access to the original.

Files are limited to 8 MiB, 50,000 entries and 64 levels. Data uses hexadecimal bytes. Dates use whole seconds in UTC. The worker refuses dates that would lose subsecond precision and keeps UID values in binary format. It checks for external changes and refuses linked or read-only originals.

    python3 -IB build.py PlistExplorer
    python3 -IB Tests/explorer.py .build
    pacific build ".build/Plist Explorer.app" --json

The worker uses libplist, libxml2, nlohmann-json and OpenSSL. Install PlistExplorer/Types.xml in the account's MIME packages directory as local.nautica.PlistExplorer.xml and refresh the MIME database before installing the bundle. Finder's system declarations are part of the Native package.
