# Nautica Network

> **Highly Experimental** · Rust preview 0.4.0 · Build 4
>
> Keep NetworkManager and systemd-resolved enabled on the desktop. Keep the preview outside your PATH. Automatic recovery runs only in the [offline virtual machine](#rehearse-recovery).

Save a virtual Ethernet profile, restart the lab and reconnect. In a separate offline test, kill the Rust service while it has a DHCP lease. Watch systemd start the original services and NetworkManager get a new lease on the same adapter.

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

The [demo](demo.sh) creates **Lagoon** in a temporary private directory. Look for `lab0`, both addresses of `link.nautica.test` and a refused route for `outside.invalid`. The lab restarts disconnected, reopens Lagoon, reconnects, checks DNS, then removes its profile. Leave system security settings intact if namespace creation fails.

![Lagoon listed as disconnected under Saved Connections in Swift Settings](docs/lagoon-disconnected.png)

*After Disconnect, Lagoon stays in Saved Connections. Open Details to connect again.*

## What works

The observer reads the desktop’s link state, addresses, counters and basic routes without probes. Only the isolated lab accepts changes. In a disposable Pacific Pilot desktop, the existing Swift Network panel can disconnect and reconnect a lab profile.

| Preview milestone | Verified behavior | Boundary |
| --- | --- | --- |
| 1. Saved profiles | Reopen after process death and guest reboot. Reject damaged files, unsafe permissions and competing writers. | Up to 128 Ethernet profiles. No secrets or saved leases. |
| 2. DHCP | Obtain and renew a lease on virtual Ethernet. Restore the previous profile when acquisition fails. | Direct DHCPv4 server and short lab timeouts. No relays or DHCPv6. |
| 3. DNS | Follow aliases, return multiple addresses, retry truncated replies over TCP and explain a route without sending a query. | A and AAAA under `.test` only. |
| 4. Ethernet | Recover on link return and respect a deliberate disconnect. | One virtual adapter. IPv6 addresses are manual. |
| 5. Wi-Fi | Check a saved profile before connecting. Require WPA3-Personal and protected management frames. | Two simulated radios and the installed wpa_supplicant. Association only. |
| 6. VPN and encrypted DNS | Connect kernel WireGuard peers and verify a TLS resolver. Reject the wrong hostname and block plaintext fallback for `vpn.test`. | One fixed guest tunnel with disposable keys and certificate. |
| 7. Recovery | Hand the same virtual DHCP adapter to the original services using systemd’s `OnFailure`. | Test units inside the VM only. |

For persistence, start `nautica-networkd --lab SOCKET --profiles DIRECTORY` with absolute paths. Use your own private directory (0700) and a fresh socket path for each run. Inspect a saved profile with `nmcli --socket SOCKET con show NAME`. Each save replaces a private file atomically. Without `--profiles` the lab keeps its profiles in memory.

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

The local zone synthesizes `link.nautica.test` and `gateway.nautica.test` directly from the active profile. Other names under `.test` can use a lab server over UDP or TCP. The reserved `vpn.test` zone requires the guest tunnel and authenticated DNS over TLS. Aliases cannot cross that boundary. The [fixture](tests/dns.rs) answers two identical lookups with one upstream request. Profile changes and disconnects clear the cache. It holds up to 128 positive answers for at most five minutes, bounded by the received TTL. No external fallback is configured.

The [wire format](src/dns/wire.rs) accepts one address question per UDP datagram or TCP connection and up to eight alias hops followed by up to eight addresses in the same response. It omits recursion, DNSSEC and multicast. The desktop [systemd-resolved interfaces](https://www.freedesktop.org/software/systemd/man/latest/systemd-resolved.service.html) include D-Bus, Varlink and NSS integration. The lab offers a private control socket and DNS packets only.

## Rehearse recovery

Run from this folder after the release build. The optional [test](tests/vm/boot.py) needs Nautica’s Arch x86-64 host tools, Python 3, KVM, QEMU, the matching kernel and its dummy, virtio-net, mac80211_hwsim and WireGuard modules, mkinitcpio BusyBox, cpio, zstd, e2fsprogs, udev, dbus-daemon, NetworkManager, systemd-resolved, wpa_supplicant, wpa_cli, a C compiler, pkg-config, libnl and OpenSSL with `SSL_set1_dnsname`. Run as a normal user. A retained QEMU runtime can be selected with `QEMU_RUNTIME`. With `NAUTICA_LEGACY` set to the offline archive directory, the harness requires its five service and client samples to match the installed executables byte for byte.

~~~sh
python3 -IB tests/vm/boot.py target/release
~~~

The harness builds a temporary initramfs and a 24 MiB scratch disk. The DHCP and systemd tests run QEMU in a fresh network namespace with only an internal virtual network. Other boots use `-nic none`. No host disk or home directory is exposed. A synthetic NetworkManager profile and a local hosts record provide the recovery data. A regular guest user runs the unchanged preview. The [guest supervisor](recovery/watch) consumes a one-boot trial marker before launch.

| Fault | Expected result |
| --- | --- |
| Occupied socket at startup | Start the original services. |
| Killed manager | Wait for exit and move the same dummy adapter back to the guest’s initial network namespace. |
| Killed DHCP manager | Boot systemd as PID 1. Confirm the old owner exited, the adapter identity matches and NetworkManager acquired a lease. |
| Frozen manager | Stop the preview after three consecutive failures of local health checks. One missed check cannot trigger recovery. |
| Missing dummy adapter | Let the original saved profile recreate the virtual device. |
| Second boot of the same disk | Use the original services immediately, without another trial. |

[Recovery](recovery/legacy) runs the original programs from the guest image. It checks the active connection, adapter index when transferred, route, libc DNS answer, original `resolvectl` answer and saved profile checksum. The process runs once and powers off. It never downgrades packages. No desktop boot units or service files are installed.

**Keep the originals on the desktop.** Before a live trial we still need authorization, desktop APIs, automatic IPv6, broader DNS support, real Wi-Fi and VPN provisioning, policy routing, suspend and resume, and recovery on representative hardware. The VM checks local service recovery. It cannot establish Internet reachability or protect a physical session.

## Start before login

Run these focused cases on a development machine with Pacific Login installed. The [guest image](tests/vm/prelogin.py) also needs labwc, Xwayland, Mesa software rendering, Inter, XKB, curl, OpenSSL, nftables and matching kernel modules. It uses a headless display and 1,800 MiB of guest RAM.

~~~sh
python3 -IB tests/vm/boot.py target/release prelogin
python3 -IB tests/vm/boot.py target/release wifi
~~~

The [boot test](tests/vm/prelogin) starts the daemon from a systemd unit before Pacific Login. The supervisor reports readiness when the isolated service answers a local request. DHCP and DNS can finish later. Login can proceed after a failed start or a one-second readiness timeout.

Four boots exercise a working link followed by a crash, no adapter, an occupied socket and a stalled start. Each must render a frame with Pacific Login’s built-in display check. The three failure cases with Ethernet must restore the original services and the same adapter. The test never enters a password, exercises PAM or starts a user session.

The guest uses a synthetic, hostname-verified DNS-over-TLS server. It checks that an outage fails closed and a separate HTTPS request validates its certificate. Guest firewall counters must show blocked outbound TCP port 80 and zero off-loopback DNS attempts on port 53, including after recovery. This does not contact a public provider, import a personal DNS profile or change the host firewall.

### Inspect a Wi-Fi profile

In the [radio guest](tests/vm/wifi), `nmcli --socket /run/lab/service device wifi security Lagoon` checks the saved policy without associating. The same checks apply at connect time. The guest requires SAE with hash-to-element, rejects WPA2 and mixed profiles, requires protected management frames and verifies a randomized station address. The supplicant handles authentication and the temporary password stays in the guest.

A shared password alone does not identify a particular access point. The test reports advertised SAE-PK and EAP-TLS capabilities separately from the WPA3 association. Public-key authentication and enterprise server-certificate checks still need compatible endpoints and independent tests.

## Verify the preview

With the locked crate cached, these checks run offline from the project folder. The Python check needs Python 3, the system NetworkManager CLI and a stable host connection for the comparison.

~~~sh
cargo test --frozen
python3 -IB tests/check.py target/release
python3 -IB tests/profiles.py target/release
~~~

The [recovery test](tests/recovery.rs) occupies the requested route metric on a second interface inside the lab. It checks that the original addresses and DNS return and the other route stays intact. [Integration checks](tests/check.py) also cover duplicate sockets, invalid messages, stale requests, host write refusal and clean isolation after the daemon exits.

### Compare with the originals

Run `python3 -IB tests/status_time.py target/release` for 30 alternating pairs of `device status` calls after warmup. Both services are running. The test includes client startup and requires identical device, type and state rows for Ethernet and Wi-Fi. The observer has fewer responsibilities than NetworkManager.

Run `python3 -IB tests/vm/boot.py target/release handoff` to time 1,000 verified UDP replies from each resolver in one guest. The preview synthesizes a local name from its profile. After recovery, systemd-resolved serves the same record from the guest hosts file. The timings cover this one warm lookup in that order. General DNS, throughput, security and reliability need separate evidence.

### Optional desktop test

This requires the Pacific Pilot development tools and an installed Nautica Native runtime. From the project folder, set `PILOT_ROOT` to the checkout containing `pacificpilot/`. The test copies the runtime into a disposable directory and loads the [test adapter](pilot/network_samples.py) only there.

~~~sh
PACIFIC_PILOT_VIEW=0 python3 -IB tests/settings.py target/release "$PILOT_ROOT" /usr/lib/pacific-native "$(mktemp -d)"
~~~

[Swift Network panel](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Swift/Settings/Network/Network.swift) · [Interface snapshots](src/links.rs) · [Lab and rollback](src/lab.rs) · [Commands and Settings data](src/report.rs) · [Socket protocol](src/lib.rs)

User 0101 + Codex · [Credits](../NOTICES.md) · [Nautica Linux 2.0](../README.md)
