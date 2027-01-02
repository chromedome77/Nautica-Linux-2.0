# Nautica Network

> **Highly Experimental** · Rust preview 0.2.0 · Build 2
>
> Keep NetworkManager and systemd-resolved enabled on the desktop. Keep the preview outside your PATH. Automatic recovery runs only in the [offline virtual machine](#rehearse-recovery).

Connect a virtual Ethernet adapter, look up its IPv4 and IPv6 addresses, then kill the Rust service in a disposable VM. The guest gives the adapter back to NetworkManager and checks a lookup through systemd-resolved. The host keeps its original services throughout.

![Lagoon connected to a virtual Ethernet adapter in Nautica’s Swift Network Settings](docs/lagoon-connected.png)

*The Rust lab supplies the Lagoon connection, its address and its gateway. Pacific Pilot supplies the sample traffic graph.*

I’ve always wanted a Linux desktop with the look and feel of macOS. Building Swift apps went well enough that I decided to build a desktop around them. Here I’m trying the next step. Can the same Swift Settings window drive a network service I wrote in Rust?

## Try it

Run from the repository root as a regular user on Nautica OS. You need Rust with Cargo, Bash, iproute2, and permission to create unprivileged user and network namespaces. The tested build used Rust 1.100.0. Cargo may need to fetch the locked libc dependency on a first build.

~~~sh
cd nautica-network
cargo build --release --locked
./demo.sh
~~~

The [demo](demo.sh) creates a private socket and a temporary Ethernet profile named **Lagoon**. Look for `lab0` in the connected state, the address of `link.nautica.test` for each family and a refused route for `outside.invalid`. The demo disconnects, deletes the profile and stops the daemon. If namespace creation fails, leave the system’s security settings intact. The lab needs no administrator privileges.

![Lagoon listed as disconnected under Saved Connections in Swift Settings](docs/lagoon-disconnected.png)

*After Disconnect, the profile is still available in this lab session. Open Details to connect it again. The profile expires when the lab exits.*

## What works

| Mode | Available today |
| --- | --- |
| **Observe** | Read host links, addresses, counters, carrier state and basic default routes. No probes or configuration changes. |
| **Lab** | Use manual IPv4 profiles with an optional static IPv6 address. The daemon checks the actual addresses, route and a DNS reply before accepting a change. A failed activation restores the previous profile. |
| **DNS** | Look up A and AAAA records in the lab. Explain a route without sending a packet and see cache counts without a log of names. |
| **Readiness** | Wait for the active profile, its configured route and a local DNS answer, even if Internet access is unavailable. |
| **Swift Settings** | Use the existing Network panel in a disposable Pacific Pilot desktop to disconnect and reconnect a lab profile. |

The [local CLI](src/bin/nmcli.rs) supports a subset of [nmcli](https://networkmanager.dev/docs/api/latest/nmcli.html). Every request requires an explicit socket. Use `./target/release/nmcli --help` for the commands and field selectors. The observer does not infer Internet reachability, Wi-Fi network names, DNS health or routing policy.

### How the resolver works

The [Rust resolver](src/dns/mod.rs) runs inside the lab daemon so the profile and DNS data change together. A fresh network namespace owns the loopback stub at `127.0.0.53:53`. The observer never opens the stub. For the duration of a lab session, all three clients take the same explicit `--socket PATH`.

| Command after the socket argument | What it checks |
| --- | --- |
| `nmcli ready` | Check the active configuration and query the stub now. |
| `nm-online -t 5` | Wait up to five seconds. Add `-x` for one attempt and `-q` for a quiet exit. Success only describes the lab. |
| `resolvectl query link.nautica.test AAAA` | Read the optional `ipv6.addresses` value over UDP. Omit `AAAA` for IPv4. |
| `resolvectl explain dock.test` | Show the chosen route or refusal without sending a query. |
| `resolvectl statistics` | See upstream requests, failures and cache hits. Use `flush-caches` to evict entries. |

The local zone synthesizes `link.nautica.test` and `gateway.nautica.test` directly from the active profile. Only other names under `.test` can reach an optional `ipv4.dns` lab server over UDP. The [fixture](tests/dns.rs) answers two identical lookups with one upstream request. Profile changes and disconnects clear the cache. It holds up to 128 positive answers for at most five minutes, bounded by the received TTL. No external fallback is configured.

The [wire format](src/dns/wire.rs) accepts one address question per UDP datagram or TCP connection and a single direct address in the upstream answer. This deliberately small subset omits aliases, larger answer sets, recursive resolution, DNSSEC, encrypted DNS and multicast. The desktop [systemd-resolved interfaces](https://www.freedesktop.org/software/systemd/man/latest/systemd-resolved.service.html) include D-Bus, Varlink and NSS integration. The lab offers a private control socket and DNS packets only.

## Rehearse recovery

Run from this folder after the release build. The optional [test](tests/vm/boot.py) needs Nautica’s Arch x86-64 host tools, Python 3, KVM, QEMU, the matching kernel and dummy module, mkinitcpio BusyBox, cpio, zstd, e2fsprogs, udev, dbus-daemon, NetworkManager and systemd-resolved. Run as a normal user. A retained QEMU runtime can be selected with `QEMU_RUNTIME`. With `NAUTICA_LEGACY` set to the offline archive directory, the harness requires its five service and client samples to match the installed executables byte for byte.

~~~sh
python3 -IB tests/vm/boot.py target/release
~~~

The harness builds a temporary initramfs and a 24 MiB scratch disk. The VM has no external network adapter, host disk or shared home. A synthetic NetworkManager profile and a local hosts record provide the recovery data. A regular guest user runs the unchanged preview. The [guest supervisor](recovery/watch) consumes a one-boot trial marker before launch.

| Fault | Expected result |
| --- | --- |
| Occupied socket at startup | Start the original services. |
| Killed manager | Wait for exit and move the same dummy adapter back to the guest’s initial network namespace. |
| Frozen manager | Stop the preview after three consecutive failures of local health checks. One missed check cannot trigger recovery. |
| Missing dummy adapter | Let the original saved profile recreate the virtual device. |
| Second boot of the same disk | Use the original services immediately, without another trial. |

[Recovery](recovery/legacy) runs the original programs from the guest image. It checks the active connection, adapter index when transferred, route, libc DNS answer, original `resolvectl` answer and saved profile checksum. The process runs once and powers off. It never downgrades packages. No desktop boot units or service files are installed.

**Before a desktop trial** we still need persistent protected profiles, DHCP, Wi-Fi and enterprise authentication, automatic IPv6, VPNs, split and encrypted DNS, policy routing, D-Bus and authorization checks, device events, suspend and resume. The guest has a minimal init and a dummy adapter. Recheck exclusive ownership, failure recovery and preservation of later edits under the real service manager with representative hardware before a handover.

## Verify the preview

With the locked crate cached, these checks run offline from the project folder. The Python check needs Python 3, the system NetworkManager CLI and a stable host connection for the comparison.

~~~sh
cargo test --frozen
python3 -IB tests/check.py target/release
~~~

The [recovery test](tests/recovery.rs) occupies the requested route metric on a second interface inside the lab. It checks that the original addresses and DNS return and the other route stays intact. [Integration checks](tests/check.py) also cover duplicate sockets, invalid messages, stale requests, host write refusal and clean isolation after the daemon exits.

### Optional desktop test

This requires the Pacific Pilot development tools and an installed Nautica Native runtime. From the project folder, set `PILOT_ROOT` to the checkout containing `pacificpilot/`. The test copies the runtime into a disposable directory and loads the [test adapter](pilot/network_samples.py) only there.

~~~sh
PACIFIC_PILOT_VIEW=0 python3 -IB tests/settings.py target/release "$PILOT_ROOT" /usr/lib/pacific-native "$(mktemp -d)"
~~~

[Swift Network panel](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Swift/Settings/Network/Network.swift) · [Interface snapshots](src/links.rs) · [Lab and rollback](src/lab.rs) · [Commands and Settings data](src/report.rs) · [Socket protocol](src/lib.rs)

User 0101 + Codex · [Credits](../NOTICES.md) · [Nautica Linux 2.0](../README.md)
