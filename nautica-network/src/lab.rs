use crate::{
    Result,
    dns::{Resolver, Zone},
    links,
};
use std::{
    collections::BTreeMap,
    fs, io,
    net::{Ipv4Addr, Ipv6Addr},
    process::Command,
};

#[derive(Clone, Debug)]
struct Profile {
    address: String,
    zone: Zone,
    v6: Option<String>,
}

fn name_valid(s: &str) -> bool {
    (1..=48).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_-.".contains(&b))
}
fn profile<'a>(args: &[&'a str]) -> Result<(&'a str, Profile)> {
    let mut options = BTreeMap::new();
    for pair in args.chunks(2) {
        if pair.len() != 2
            || !matches!(
                pair[0],
                "type"
                    | "ifname"
                    | "con-name"
                    | "ipv4.method"
                    | "ipv4.addresses"
                    | "ipv4.gateway"
                    | "ipv6.addresses"
                    | "ipv4.dns"
            )
            || options.insert(pair[0], pair[1]).is_some()
        {
            return Err("Unknown, duplicate or incomplete option".into());
        }
    }
    let field = |key| options.get(key).copied().unwrap_or("");
    let name = field("con-name");
    if field("type") != "ethernet"
        || field("ifname") != "lab0"
        || field("ipv4.method") != "manual"
        || !name_valid(name)
    {
        return Err("Use a named manual Ethernet profile for lab0".into());
    }
    let (address, bits) = field("ipv4.addresses")
        .split_once('/')
        .ok_or("Missing IPv4 prefix")?;
    let ip = address
        .parse::<Ipv4Addr>()
        .map_err(|_| "Invalid IPv4 address")?;
    let prefix = bits
        .parse::<u32>()
        .ok()
        .filter(|n| (1..=30).contains(n))
        .ok_or("Use /1 through /30")?;
    let mask = u32::MAX << (32 - prefix);
    let net = u32::from(ip) & mask;
    let valid = |ip: Ipv4Addr| {
        let n = u32::from(ip);
        (n & mask) == net
            && n != net
            && n != net | !mask
            && !ip.is_loopback()
            && ip.octets()[0] != 0
            && ip.octets()[0] < 224
    };
    if !valid(ip) {
        return Err("Invalid host address".into());
    }
    let gateway = options
        .get("ipv4.gateway")
        .map(|s| s.parse::<Ipv4Addr>())
        .transpose()
        .map_err(|_| "Invalid gateway")?;
    if gateway.is_some_and(|g| g == ip || !valid(g)) {
        return Err("Gateway must be a different host on the same subnet".into());
    }
    let server = options
        .get("ipv4.dns")
        .map(|s| s.parse::<Ipv4Addr>())
        .transpose()
        .map_err(|_| "Invalid DNS server")?;
    if server.is_some_and(|s| s != Ipv4Addr::LOCALHOST && (!valid(s) || s == ip)) {
        return Err(
            "Use the lab loopback fixture or another host on the lab subnet for DNS".into(),
        );
    }
    let v6 = options
        .get("ipv6.addresses")
        .map(|s| -> Result<_> {
            let (a, n) = s.split_once('/').ok_or("Missing IPv6 prefix")?;
            let addr = a.parse::<Ipv6Addr>().map_err(|_| "Invalid IPv6 address")?;
            let prefix = n
                .parse::<u8>()
                .ok()
                .filter(|n| (1..=128).contains(n))
                .ok_or("Invalid IPv6 prefix")?;
            if addr.is_unspecified()
                || addr.is_loopback()
                || addr.is_multicast()
                || addr.is_unicast_link_local()
                || addr.to_ipv4().is_some()
            {
                return Err("Use a unicast IPv6 address for lab0".into());
            }
            Ok((addr, prefix))
        })
        .transpose()?;
    Ok((
        name,
        Profile {
            address: format!("{ip}/{prefix}"),
            zone: Zone {
                link: ip,
                gateway,
                v6: v6.map(|(ip, _)| ip),
                server,
            },
            v6: v6.map(|(ip, b)| format!("{ip}/{b}")),
        },
    ))
}

pub struct Lab {
    pub(crate) dns: Resolver,
    profiles: BTreeMap<String, Profile>,
    active: Option<String>,
    net: std::path::PathBuf,
}
fn namespace() -> Result<std::path::PathBuf> {
    fs::read_link("/proc/thread-self/ns/net").map_err(|e| e.to_string())
}
impl Lab {
    pub fn new() -> Result<Self> {
        let host = namespace()?;
        let (uid, gid) = unsafe { (libc::getuid(), libc::getgid()) };
        if uid == 0 || uid != unsafe { libc::geteuid() } {
            return Err("Start as a regular user".into());
        }
        // No switch, environment variable or protocol request can opt out of namespace creation.
        if unsafe { libc::unshare(libc::CLONE_NEWUSER | libc::CLONE_NEWNET) } != 0 {
            return Err(io::Error::last_os_error().to_string());
        }
        for (file, line) in [
            ("setgroups", "deny".into()),
            ("uid_map", format!("0 {uid} 1")),
            ("gid_map", format!("0 {gid} 1")),
        ] {
            fs::write(format!("/proc/self/{file}"), line).map_err(|e| e.to_string())?;
        }
        let net = namespace()?;
        if net == host || links::snapshot(true)?.iter().any(|d| !d.loopback) {
            return Err("Isolation failed".into());
        }
        let lab = Self {
            dns: Resolver::default(),
            net,
            profiles: BTreeMap::new(),
            active: None,
        };
        lab.ip(&["link", "add", "lab0", "type", "dummy"])?;
        lab.ip(&["link", "set", "lo", "up"])?;
        lab.dns
            .start()
            .map_err(|e| format!("Lab DNS failed to start: {e}"))?;
        Ok(lab)
    }
    fn ip(&self, args: &[&str]) -> Result<()> {
        if namespace()? != self.net {
            return Err("Network namespace changed".into());
        }
        let r = Command::new("/usr/bin/ip")
            .env_clear()
            .args(args)
            .output()
            .map_err(|e| e.to_string())?;
        if r.status.success() {
            Ok(())
        } else {
            Err(format!(
                "Adapter operation failed: {}",
                String::from_utf8_lossy(&r.stderr).trim()
            ))
        }
    }
    fn configure(&self, p: Option<&Profile>) -> Result<()> {
        self.dns.switch(None);
        self.ip(&["link", "set", "lab0", "down"])?;
        self.ip(&["-4", "address", "flush", "dev", "lab0"])?;
        if std::path::Path::new("/proc/net/if_inet6").exists() {
            self.ip(&["-6", "address", "flush", "dev", "lab0", "scope", "global"])?;
        }
        if let Some(p) = p {
            self.ip(&["address", "add", &p.address, "dev", "lab0"])?;
            if let Some(addr) = &p.v6 {
                self.ip(&["-6", "address", "add", addr, "dev", "lab0", "nodad"])?;
            }
            self.ip(&["link", "set", "lab0", "up"])?;
            if let Some(g) = p.zone.gateway {
                self.ip(&[
                    "route",
                    "add",
                    "default",
                    "via",
                    &g.to_string(),
                    "dev",
                    "lab0",
                    "metric",
                    "100",
                ])?;
            }
        }
        self.verify(p)?;
        self.dns.switch(p.map(|p| p.zone));
        if let Some(p) = p {
            self.dns.probe(p.zone.link)?
        }
        Ok(())
    }
    fn verify(&self, p: Option<&Profile>) -> Result<()> {
        let dev = links::snapshot(true)?
            .into_iter()
            .find(|d| d.name == "lab0")
            .ok_or("Adapter disappeared")?;
        let matches = match p {
            Some(p) => {
                dev.connected()
                    && dev.addrs[0].contains(&p.address)
                    && p.v6.as_ref().is_none_or(|addr| dev.addrs[1].contains(addr))
                    && dev.routes[0] == p.zone.gateway.map(|g| (100, g.to_string()))
            }
            None => !dev.up && dev.addrs[0].is_empty() && dev.routes[0].is_none(),
        };
        if !matches {
            return Err("Configuration readback failed".into());
        }
        Ok(())
    }
    fn change(&mut self, name: Option<&str>) -> Result<()> {
        let target = name
            .map(|n| self.profiles.get(n).ok_or("Unknown profile"))
            .transpose()?;
        if let Err(error) = self.configure(target) {
            let previous = self.active.as_ref().and_then(|n| self.profiles.get(n));
            if let Err(rollback) = self.configure(previous) {
                self.dns.switch(None);
                self.active = None;
                return Err(format!(
                    "{error}. Recovery failed: {rollback}. Restart the isolated lab."
                ));
            }
            return Err(format!("{error}. Previous configuration restored."));
        }
        self.active = name.map(String::from);
        Ok(())
    }
    pub fn ready(&self) -> Result<String> {
        let p = self
            .profiles
            .get(self.active())
            .ok_or("No active lab profile")?;
        self.verify(Some(p))?;
        self.dns.probe(p.zone.link)?;
        Ok(format!(
            "{} ready · lab0 and local DNS verified · Internet untested\n",
            self.active()
        ))
    }
    pub fn address(&self, name: &str) -> Option<(&str, Ipv4Addr, Option<Ipv4Addr>)> {
        let p = self.profiles.get(name)?;
        let (addr, bits) = p.address.split_once('/')?;
        let mask = u32::MAX << (32 - bits.parse::<u32>().ok()?);
        Some((addr, Ipv4Addr::from(mask), p.zone.gateway))
    }
    pub fn active(&self) -> &str {
        self.active.as_deref().unwrap_or("")
    }
    pub fn names(&self) -> impl Iterator<Item = &str> {
        self.profiles.keys().map(String::as_str)
    }
    pub fn run(&mut self, args: &[&str]) -> Result<String> {
        match args {
            ["add", fields @ ..] => {
                let (name, p) = profile(fields)?;
                if self.profiles.len() >= 128 || self.profiles.contains_key(name) {
                    return Err("Duplicate profile or profile limit reached".into());
                }
                self.profiles.insert(name.into(), p);
                Ok(format!("Added {name} in this lab session.\n"))
            }
            ["up", name] => {
                self.change(Some(name))?;
                Ok(format!("Activated {name} on lab0.\n"))
            }
            ["down", name] if self.active.as_deref() == Some(name) => {
                self.change(None)?;
                Ok(format!("Disconnected {name}.\n"))
            }
            ["delete", name] if self.active() != *name && self.profiles.remove(*name).is_some() => {
                Ok(format!("Deleted {name}.\n"))
            }
            _ => Err(
                "Unsupported command, unknown profile or invalid active state. See --help.".into(),
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reject_invalid_profiles() {
        let mut a = [
            "type",
            "ethernet",
            "ifname",
            "lab0",
            "con-name",
            "test",
            "ipv4.method",
            "manual",
            "ipv4.addresses",
            "192.0.2.7/24",
            "ipv4.gateway",
            "192.0.2.1",
        ];
        assert!(profile(&a).is_ok());
        for (i, invalid) in [
            (3, "host0"),
            (5, "bad\tname"),
            (9, "127.0.0.1/24"),
            (9, "192.0.2.7/256"),
            (9, "192.0.2.255/24"),
            (11, "192.0.2.7"),
            (11, "198.51.100.1"),
        ] {
            let old = a[i];
            a[i] = invalid;
            assert!(profile(&a).is_err());
            a[i] = old;
        }
        assert!(profile(&[&a[..], &a[..2]].concat()).is_err());
        for pair in [
            ["ipv4.dns", "127.0.0.53"],
            ["ipv4.dns", "203.0.113.1"],
            ["ipv6.addresses", "::1/128"],
            ["ipv6.addresses", "2001:db8::5/129"],
        ] {
            assert!(profile(&[&a[..], &pair].concat()).is_err());
        }
    }
}
