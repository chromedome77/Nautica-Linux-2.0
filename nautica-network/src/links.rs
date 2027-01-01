use crate::Result;
use std::{
    collections::BTreeMap,
    ffi::CStr,
    fs, io,
    net::{Ipv4Addr, Ipv6Addr},
};

#[derive(Default, Debug)]
pub struct Link {
    pub name: String,
    pub up: bool,
    pub running: bool,
    pub wifi: bool,
    kind: Option<&'static str>,
    pub loopback: bool,
    pub addrs: [Vec<String>; 2],
    pub routes: [Option<(u32, String)>; 2],
    pub mtu: String,
    pub speed: String,
    pub rx: String,
    pub tx: String,
}
impl Link {
    pub fn connected(&self) -> bool {
        self.up && self.running && self.addrs.iter().any(|a| !a.is_empty())
    }
    pub fn kind(&self) -> &str {
        if self.loopback {
            "loopback"
        } else if self.wifi {
            "wifi"
        } else {
            self.kind.unwrap_or("other")
        }
    }
    pub fn state(&self) -> &str {
        if self.connected() {
            "connected"
        } else if !self.running && !self.wifi {
            "unavailable"
        } else {
            "disconnected"
        }
    }
    pub fn gateway(&self, v: usize) -> &str {
        self.routes[v].as_ref().map_or("", |r| &r.1)
    }
    pub fn metric(&self) -> Option<u32> {
        self.routes.iter().flatten().map(|r| r.0).min()
    }
}

fn route(line: &str, v6: bool) -> Option<(&str, u32, String)> {
    let parts: Vec<_> = line.split_ascii_whitespace().collect();
    let hex = |s: &str| u32::from_str_radix(s, 16).ok();
    let (name, metric, flags, gateway) = if v6 {
        if parts.len() != 10 || parts[0] != "0".repeat(32) || parts[1] != "00" || parts[3] != "00" {
            return None;
        }
        (
            parts[9],
            hex(parts[5])?,
            hex(parts[8])?,
            Ipv6Addr::from(u128::from_str_radix(parts[4], 16).ok()?).to_string(),
        )
    } else {
        if parts.len() < 8 || parts[1] != "00000000" || parts[7] != "00000000" {
            return None;
        }
        (
            parts[0],
            parts[6].parse().ok()?,
            hex(parts[3])?,
            Ipv4Addr::from(hex(parts[2])?.to_ne_bytes()).to_string(),
        )
    };
    if flags & 0x201 != 1 {
        return None;
    }
    Some((
        name,
        metric,
        if flags & 2 == 0 {
            String::new()
        } else {
            gateway
        },
    ))
}
pub fn snapshot(lab: bool) -> Result<Vec<Link>> {
    let mut links = BTreeMap::new();
    let mut first = std::ptr::null_mut();
    // getifaddrs allocates a list. Only copy addresses of the matching family before releasing it.
    unsafe {
        if libc::getifaddrs(&mut first) != 0 {
            return Err(io::Error::last_os_error().to_string());
        }
        let mut ptr = first;
        while let Some(a) = ptr.as_ref() {
            ptr = a.ifa_next;
            if a.ifa_name.is_null() {
                continue;
            }
            let Ok(name) = CStr::from_ptr(a.ifa_name).to_str() else {
                continue;
            };
            if name.contains(char::is_control) || name.contains('/') || matches!(name, "." | "..") {
                continue;
            }
            let flags = a.ifa_flags as i32;
            let link = links.entry(name.to_owned()).or_insert_with(|| Link {
                name: name.into(),
                up: flags & libc::IFF_UP != 0,
                running: flags & libc::IFF_RUNNING != 0,
                loopback: flags & libc::IFF_LOOPBACK != 0,
                ..Link::default()
            });
            if a.ifa_addr.is_null() || a.ifa_netmask.is_null() {
                continue;
            }
            match (*a.ifa_addr).sa_family as i32 {
                libc::AF_INET => {
                    let ip =
                        |p: *const libc::sockaddr| (*p.cast::<libc::sockaddr_in>()).sin_addr.s_addr;
                    let addr = Ipv4Addr::from(ip(a.ifa_addr).to_ne_bytes());
                    link.addrs[0].push(format!("{addr}/{}", ip(a.ifa_netmask).count_ones()));
                }
                libc::AF_INET6 => {
                    let ip = |p: *const libc::sockaddr| {
                        (*p.cast::<libc::sockaddr_in6>()).sin6_addr.s6_addr
                    };
                    let addr = Ipv6Addr::from(ip(a.ifa_addr));
                    link.addrs[1].push(format!(
                        "{addr}/{}",
                        u128::from_be_bytes(ip(a.ifa_netmask)).count_ones()
                    ));
                }
                _ => {}
            }
        }
        libc::freeifaddrs(first);
    }
    for (v, path) in ["/proc/net/route", "/proc/net/ipv6_route"]
        .iter()
        .enumerate()
    {
        let routes = match fs::read_to_string(path) {
            Ok(data) => data,
            Err(e) if v == 1 && e.kind() == io::ErrorKind::NotFound => continue,
            Err(e) => return Err(format!("Cannot read {path}: {e}")),
        };
        for line in routes.lines() {
            if let Some((name, metric, gw)) = route(line, v == 1)
                && let Some(l) = links.get_mut(name)
                && l.routes[v].as_ref().is_none_or(|r| r.0 > metric)
            {
                l.routes[v] = Some((metric, gw))
            }
        }
    }
    for l in links.values_mut() {
        // The host sysfs mount still describes the original namespace in a lab.
        if lab {
            if l.name == "lab0" {
                l.kind = Some("ethernet")
            }
            continue;
        }
        let root = format!("/sys/class/net/{}", l.name);
        let read = |file: &str| {
            fs::read_to_string(format!("{root}/{file}"))
                .ok()
                .and_then(|s| s.trim().parse::<u64>().ok())
                .map(|n| n.to_string())
                .unwrap_or_default()
        };
        l.wifi = std::path::Path::new(&root).join("wireless").exists();
        let path = std::path::Path::new(&root);
        let devtype = fs::read_to_string(path.join("uevent")).unwrap_or_default();
        let devtype = devtype
            .lines()
            .find_map(|line| line.strip_prefix("DEVTYPE="));
        l.kind = match devtype {
            Some("bridge") => Some("bridge"),
            Some("vlan") => Some("vlan"),
            Some("bond") => Some("bond"),
            Some("wireguard") => Some("wireguard"),
            _ if path.join("tun_flags").exists() => Some("tun"),
            _ if read("type") == "1" && path.join("device").exists() => Some("ethernet"),
            _ => None,
        };
        l.mtu = read("mtu");
        l.speed = read("speed");
        l.rx = read("statistics/rx_bytes");
        l.tx = read("statistics/tx_bytes");
    }
    let mut sorted: Vec<_> = links.into_values().collect();
    sorted.sort_by_key(|l| (!l.connected(), l.metric().unwrap_or(u32::MAX), l.loopback));
    Ok(sorted)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn defaults() {
        assert_eq!(
            route("lab0 00000000 010200C0 0003 0 0 40 00000000", false),
            Some(("lab0", 40, "192.0.2.1".into()))
        );
        for invalid in [
            "",
            "lab0 00000000 0 0201 0 0 1 00000000",
            "lab0 00000000 0 0000 0 0 1 00000000",
            "lab0 00000000 0 0001 0 0 1 0000FFFF",
        ] {
            assert!(route(invalid, false).is_none())
        }
        let v6 = "00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000064 0 0 00000003 lab0";
        assert_eq!(route(v6, true), Some(("lab0", 100, "fe80::1".into())));
    }
}
