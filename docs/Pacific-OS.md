# Nautica OS architecture and plans

[Current architecture](nautica-os.svg) · Native source 0.4.0-31.3, 26 December 2026. The detailed roadmap below records earlier milestones. Marks: ● works · ◐ in part or only tried in a virtual machine · ○ planned.

## 1. Today, on Arch Linux

```mermaid
flowchart TB
    subgraph person["What the person sees"]
        login["● Login screen<br/>Swift, greetd"]
        native["● Pacific-Native, one Swift program<br/>desktop, Dock, menu bar, Finder, Settings, Spotlight, own apps"]
        guests["● Other programs<br/>browsers, Steam, Blender, Claude"]
    end
    subgraph windows["Windows"]
        labwc["◐ labwc with Pacific's patch<br/>one stacking order for all windows"]
        inner["● labwc inside the wall<br/>Native draws one surface into it"]
    end
    subgraph host["Outside the wall"]
        broker["● broker and services, Python<br/>fixed requests, checks, status files"]
        update["● pacific-update, pacific-admin<br/>changes with approval"]
        sentinel["● pacific-sentinel<br/>puts back the last good versions"]
    end
    subgraph base["Arch Linux"]
        daemons["NetworkManager, BlueZ, PipeWire, ufw, systemd, pacman"]
        kernel["Linux kernel, Mesa, NVIDIA driver"]
    end
    login -->|"starts the session"| labwc
    native --> inner --> labwc
    guests --> labwc
    native <-->|"requests and status files"| broker
    broker --> daemons
    update --> daemons
    sentinel --> update
    labwc --> kernel
    daemons --> kernel
```

| Part | Source |
| --- | --- |
| Desktop, services, patch of the window server | this repository, branch `native-0.4` |
| Shared Swift controls, geometry and models | `native/Kit` |
| Login screen, earlier desktop (Hybrid), test tools, list of changes | repository `pacific` |
| Parts that replace NetworkManager and BlueZ | this repository, branch `bridges` |
| FreeBSD | repository `pacific`, branch `pacific-freebsd` |

## 2. Proposal: Pacific on FreeBSD

**Goal:** a FreeBSD distribution of its own. A USB stick starts a traditional installer, and the installed computer opens with Pacific's login screen and Pacific-Native. The desktop is built from the same source as on Linux; only what lies below it changes.

```mermaid
flowchart TB
    subgraph same["The same source on both systems"]
        ui["◐ Pacific-Native in Swift"]
        kit["◐ PacificNativeKit"]
        greeter["◐ Login screen with greetd"]
    end
    contract["Border: status files and fixed requests.<br/>Nothing above it names a daemon or a kernel"]
    subgraph linux["Linux part"]
        l1["● NetworkManager, BlueZ, PipeWire, ufw"]
        l2["● bwrap, seccomp"]
        l3["● systemd, pacman"]
    end
    subgraph bsd["FreeBSD part"]
        b1["○ netlink, wpa_supplicant, OSS, pf"]
        b2["○ jail"]
        b3["○ rc.d, pkg"]
        b4["◐ drm-kmod, seatd"]
    end
    ui --> contract
    kit --> ui
    greeter --> contract
    contract --> linux
    contract --> bsd
```

### The installer

Nothing is written to a disk before the one confirmation.

```mermaid
flowchart LR
    stick["USB stick"] --> hw["Hardware<br/>what works, what has no driver"]
    hw --> lang["Language, keyboard,<br/>network"]
    lang --> disk["Disk<br/>whole, free space, or by hand;<br/>encryption if wanted"]
    disk --> admin["Administrator<br/>and time zone"]
    admin --> sum{"Summary of what<br/>is erased. Go on?"}
    sum -->|"No"| disk
    sum -->|"Yes"| write["Write partitions,<br/>ZFS, packages"]
    write --> first["First start:<br/>graphics driver on trial"]
    first --> desk["Login screen,<br/>Pacific-Native"]
```

| Question | Choice | Why |
| --- | --- | --- |
| Base system | FreeBSD 15.2 from packages (pkgbase) | recommended by its release notes; the old archives go away with 16.0 |
| Screens | `bsddialog`, own order | FreeBSD's `bsdinstall auto` writes partitions before it has asked everything |
| File system | ZFS | FreeBSD's first choice, and the boot menu can go back to an earlier system |
| Encryption | GELI | the kind that FreeBSD's loader can open |
| Beside another system | only free space, with an EFI partition of its own | the other system's partitions stay as they are. Shrinking them isn't offered |
| If something fails | LightDM and Xfce stay installed | Native hasn't run on a real graphics card there yet |

**State:** the USB image with Native in a window and the login screen work in a virtual machine. The installer is being written and has never run. Nothing has been tried on a real computer. Until the FreeBSD services exist, these are empty or without effect in Native: Activity Monitor, network, firewall, Bluetooth, sound, hardware, Software Update. Details: `docs/STATUS.md` in the repository `pacific`, branch `pacific-freebsd`.

## 3. Goals

```mermaid
flowchart LR
    subgraph now["1 · Now"]
        a1["◐ First real sign-in with 0.4.0-19"]
        a2["◐ FreeBSD installer"]
        a3["◐ Behaviour like macOS 15,<br/>checked by use"]
    end
    subgraph next["2 · Next"]
        c1["○ pacificd: one small service with rights"]
        c2["◐ Own network and Bluetooth parts"]
        c3["○ A space with walls for each foreign app"]
        c4["◐ Screen recording on the graphics card"]
    end
    subgraph later["3 · Later"]
        d1["○ Native tools: Console, Disk Utility,<br/>Keychain Access, Calculator, Video Player"]
        d2["○ One graphics SDK on Vulkan<br/>for NVIDIA, AMD and Intel"]
        d3["○ Full menus of foreign apps<br/>in the menu bar"]
    end
    goal(["One Pacific,<br/>on Linux and FreeBSD"])
    a1 --> c3
    a2 --> c2
    a3 --> d1
    c1 --> c2 --> goal
    c3 --> d3 --> goal
    c4 --> d2 --> goal
    d1 --> goal
```

The order inside each step is a proposal; the user decides. The reasons are in [A pure system](Purity.md) and, on the branch `bridges`, in `docs/Portability.md`.

**Rules that don't change on the way:** the system itself is native and foreign apps are guests; the person approves changes to the system; there is always a way back; unknown is shown as unknown; encryption protocols are never written anew.
