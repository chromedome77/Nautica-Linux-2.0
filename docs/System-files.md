# Where a Native system file lands

The [package recipe](../native/PKGBUILD) decides the final path. Its `package()` function assembles a temporary root called `$pkgdir`. Remove that prefix to get the installed host path. Compiling alone leaves the running system unchanged.

## Follow a video decoder

```mermaid
flowchart TD
    A["Native/native/PlayerVideo.cpp"] --> B["native/build.sh"]
    B --> C["$srcdir/bin/pacific-video"]
    C --> D["PKGBUILD · package()"]
    D --> E["$pkgdir/usr/lib/pacific-native/pacific-video"]
    E --> F["Packages/pacific-native-0.5.0-160.1-x86_64.pkg.tar.zst"]
    F --> G["/usr/bin/pacific-update"]
    G --> H["/usr/lib/pacific-native/pacific-video"]
    H --> I["Isolated decoder launched for eligible video"]
    A -. "archive verified tree" .-> J["Sources/Native-0.5.0-160.1/"]
    F -. "record version and SHA-256" .-> K["Desktop/nautica.json"]
```

The examples use the workspace root `~/Projects/NauticaOS` and build 0.5.0-160.1. Private builds use a separate worktree and scratch directory. The verified package goes into `Packages/`, its digest into `Packages/SHA256SUMS`, and the matching source and offline inputs into `Sources/`. The previous package remains available for recovery.

## Installed files and session views

```mermaid
flowchart TD
    A["Native/native/"] --> B["Swift/Apps/Player.swift + drawing code"]
    A --> C["host/media/*.nmedia"]
    B --> D["/usr/lib/pacific-native/PacificNative"]
    C --> E["/usr/lib/pacific-native/host/media/"]
    L["/usr/bin/pacific-native"] --> M["/usr/lib/pacific-native/start.py"]
    M --> E
    D -->|"read-only mount at sign-in"| F["/opt/pacific-native/PacificNative"]
    E -->|"status and surface socket"| G["/run/player/"]
    F --> G
    H["~/.local/share/pacific-native/"] -->|"private writable mount"| I["/run/native-data/"]
    I --> J["Music/"]
    I --> K["Videos/"]
```

* **Built-in Player** compiles into the desktop executable. The [launcher](../native/start.py) runs host services separately. The C++ decoder runs in its own restricted process and receives an open media file. The [session mounts](../native/host/core/isolation.ncore) expose selected files to the desktop.
* **Playback state** lives in a [temporary channel](../native/host/core/settings_channel.ncore) under `/dev/shm/pacific-player-*`. The desktop sees it at `/run/player`. CPU previews use rotating frame files. GPU previews pass buffer handles through a socket. Neither path stores decoded frames in the user's video library.
* **User files** such as `/run/native-data/Videos/Study.mp4` are the same files as `~/.local/share/pacific-native/Videos/Study.mp4` on the host. Separately shared Music and Videos folders keep their original locations.
* **Standalone apps** can install as `~/Applications/Example.app`. Their retained packages live under `Packages/Apps/` with corresponding sources under `Sources/`. They have a separate build and installation path.

The host currently uses Linux package locations under `/usr`. A proposed move to `/System` and `/Library` remains future work. This build leaves boot files, user data and VM disks in place.

## Verify a path

```sh
pacman -Ql pacific-native | grep '/pacific-video$'
pacman -Qo /usr/lib/pacific-native/pacific-video
readlink -f /usr/bin/pacific-native
pacman -Qkk pacific-native
```
