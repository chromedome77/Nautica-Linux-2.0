# Nautica Network

> **Highly Experimental** · Rust preview 0.1.0 · Build 1
>
> Keep NetworkManager enabled. Leave the preview binaries in the build directory, outside your PATH. This project has no installer, startup service or reboot takeover.

![Lagoon connected to a virtual Ethernet adapter in Nautica’s Swift Network Settings](docs/lagoon-connected.png)

*The Rust lab supplies the Lagoon connection, its address and its gateway. Pacific Pilot supplies the sample traffic graph.*

I’ve always wanted a Linux desktop with the look and feel of macOS. Building Swift apps went well enough that I decided to build a desktop around them. Here I’m trying the next step. Can the same Swift Settings window drive a network service I wrote in Rust?

The preview can connect and disconnect a virtual Ethernet adapter. The daemon creates a fresh Linux user and network namespace for the experiment. NetworkManager continues to run the host connection.

## Try it

Run from the repository root as a regular user on Nautica OS. You need Rust with Cargo, Bash, iproute2, and permission to create unprivileged user and network namespaces. The tested build used Rust 1.100.0. Cargo may need to fetch the locked libc dependency on a first build.

~~~sh
cd nautica-network
cargo build --release --locked
./demo.sh
~~~

The [demo](demo.sh) creates a private socket and a temporary Ethernet profile named **Lagoon**. Look for `lab0` in the connected state. The demo prints a route check, disconnects, deletes the profile and stops the daemon. If namespace creation fails, leave the system’s security settings intact. The lab needs no administrator privileges.

![Lagoon listed as disconnected under Saved Connections in Swift Settings](docs/lagoon-disconnected.png)

*After Disconnect, the profile is still available in this lab session. Open Details to connect it again. The profile expires when the lab exits.*

## What works

| Mode | Available today |
| --- | --- |
| **Observe** | Read host links, addresses, counters, carrier state and basic default routes. No probes or configuration changes. |
| **Lab** | Create, activate, disconnect and delete in-memory manual IPv4 profiles on the virtual adapter. Check the result and restore the previous configuration if activation fails. |
| **Swift Settings** | Use the existing Network panel in a disposable Pacific Pilot desktop to disconnect and reconnect a lab profile. |

The [local CLI](src/bin/nmcli.rs) supports a subset of [nmcli](https://networkmanager.dev/docs/api/latest/nmcli.html). Every request requires an explicit socket. Use `./target/release/nmcli --help` for the commands and field selectors. The observer does not infer Internet reachability, Wi-Fi network names, DNS health or routing policy.

**Still needed before a live handover** — persistent profiles, Wi-Fi authentication, DHCP, IPv6 configuration, DNS, VPNs, policy routing, authorization, D-Bus compatibility, device events and recovery after suspend or reboot. A live handover would also need a tested way to prevent two managers from controlling the same interface.

## Verify the preview

With the locked crate cached, these checks run offline from the project folder. The Python check needs Python 3, the system NetworkManager CLI and a stable host connection for the comparison.

~~~sh
cargo test --frozen
python3 -IB tests/check.py target/release
~~~

The [recovery test](tests/recovery.rs) occupies the requested route metric on a second interface inside the lab. It checks that the original address returns and the other route stays intact. [Integration checks](tests/check.py) also cover duplicate sockets, invalid messages, stale requests, host write refusal and clean isolation after the daemon exits.

### Optional desktop test

This requires the Pacific Pilot development tools and an installed Nautica Native runtime. From the project folder, set `PILOT_ROOT` to the checkout containing `pacificpilot/`. The test copies the runtime into a disposable directory and loads the [test adapter](pilot/network_samples.py) only there.

~~~sh
PACIFIC_PILOT_VIEW=0 python3 -IB tests/settings.py target/release "$PILOT_ROOT" /usr/lib/pacific-native "$(mktemp -d)"
~~~

[Swift Network panel](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Swift/Settings/Network/Network.swift) · [Interface snapshots](src/links.rs) · [Lab and rollback](src/lab.rs) · [Commands and Settings data](src/report.rs) · [Socket protocol](src/lib.rs)

User 0101 + Codex · [Credits](../NOTICES.md) · [Nautica Linux 2.0](../README.md)
