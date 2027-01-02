mod dhcp;
mod store;
mod vpn;
mod wifi;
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
    time::{Duration, Instant},
};

#[derive(Clone, Debug)]
enum Profile {
    Manual(Config),
    Auto,
}
#[derive(Clone, Debug)]
struct Config {
    address: String,
    zone: Zone,
    v6: Option<String>,
}

impl Profile {
    fn fields(&self, name: &str) -> String {
        match self {
            Self::Manual(p) => p.fields(name),
            Self::Auto => {
                format!("type\tethernet\tifname\tlab0\tcon-name\t{name}\tipv4.method\tauto")
            }
        }
    }
}
impl Config {
    fn fields(&self, name: &str) -> String {
        let mut fields = format!(
            "type\tethernet\tifname\tlab0\tcon-name\t{name}\tipv4.method\tmanual\tipv4.addresses\t{}",
            self.address
        );
        if let Some(g) = self.zone.gateway {
            fields += &format!("\tipv4.gateway\t{g}")
        }
        if let Some(v6) = &self.v6 {
            fields += &format!("\tipv6.addresses\t{v6}")
        }
        if let Some(server) = self.zone.server {
            fields += &format!("\tipv4.dns\t{server}")
        }
        fields
    }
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
    if field("type") != "ethernet" || field("ifname") != "lab0" || !name_valid(name) {
        return Err("Use a named Ethernet profile for lab0".into());
    }
    if field("ipv4.method") == "auto" && options.len() == 4 {
        return Ok((name, Profile::Auto));
    }
    if field("ipv4.method") != "manual" {
        return Err("Use manual addressing or auto without static options".into());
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
        Profile::Manual(Config {
            address: format!("{ip}/{prefix}"),
            zone: Zone {
                link: ip,
                gateway,
                v6: v6.map(|(ip, _)| ip),
                server,
            },
            v6: v6.map(|(ip, b)| format!("{ip}/{b}")),
        }),
    ))
}

pub struct Lab {
    pub(crate) dns: Resolver,
    profiles: BTreeMap<String, Profile>,
    store: Option<store::Store>,
    active: Option<String>,
    index: u32,
    waiting: Option<String>,
    lease: Option<dhcp::Lease>,
    tunnel: bool,
    net: std::path::PathBuf,
}
pub(crate) fn guest(case: &str) -> bool {
    let key = format!("nautica_case={case}");
    std::path::Path::new("/etc/guest-bus.conf").is_file()
        && fs::read_to_string("/proc/cmdline").is_ok_and(|s| s.split_whitespace().any(|x| x == key))
}
fn namespace() -> Result<std::path::PathBuf> {
    fs::read_link("/proc/thread-self/ns/net").map_err(|e| e.to_string())
}
impl Lab {
    pub fn new() -> Result<Self> {
        Self::open(None)
    }
    pub fn open(directory: Option<&std::path::Path>) -> Result<Self> {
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
        let (store, profiles) = match directory {
            Some(path) => {
                let (store, profiles) = store::Store::open(path)?;
                (Some(store), profiles)
            }
            None => (None, BTreeMap::new()),
        };
        let lab = Self {
            dns: Resolver::default(),
            net,
            profiles,
            store,
            active: None,
            index: 0,
            waiting: None,
            lease: None,
            tunnel: false,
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
    fn link_up(&self) -> Result<()> {
        self.ip(&["link", "set", "lab0", "up"])?;
        for _ in 0..150 {
            if links::snapshot(true)?
                .iter()
                .any(|d| d.name == "lab0" && d.running)
            {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        Err("No carrier on lab0".into())
    }
    fn configure(&self, p: Option<&Config>) -> Result<()> {
        self.dns.switch(None);
        self.ip(&["link", "set", "lab0", "down"])?;
        self.ip(&["-4", "address", "flush", "dev", "lab0"])?;
        if std::path::Path::new("/proc/net/if_inet6").exists() {
            self.ip(&["-6", "address", "flush", "dev", "lab0", "scope", "global"])?;
        }
        self.apply(p)
    }
    fn apply(&self, p: Option<&Config>) -> Result<()> {
        if let Some(p) = p {
            self.ip(&["address", "add", &p.address, "dev", "lab0"])?;
            if let Some(addr) = &p.v6 {
                self.ip(&["-6", "address", "add", addr, "dev", "lab0", "nodad"])?;
            }
            self.link_up()?;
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
    fn verify(&self, p: Option<&Config>) -> Result<()> {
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
    fn config(&self, name: &str) -> Option<&Config> {
        match self.profiles.get(name)? {
            Profile::Manual(p) => Some(p),
            Profile::Auto if name == self.active() => {
                self.lease.as_ref().map(|lease| &lease.config)
            }
            _ => None,
        }
    }
    fn change(&mut self, name: Option<&str>) -> Result<()> {
        let target = name
            .map(|n| self.profiles.get(n).ok_or("Unknown profile"))
            .transpose()?;
        if name.is_none()
            && let Some(lease) = &self.lease
        {
            lease.release()
        }
        let apply = || -> Result<Option<dhcp::Lease>> {
            match target {
                Some(Profile::Auto) => {
                    self.configure(None)?;
                    self.link_up()?;
                    let lease = dhcp::acquire()?;
                    self.apply(Some(&lease.config))?;
                    Ok(Some(lease))
                }
                _ => {
                    self.configure(name.and_then(|n| self.config(n)))?;
                    Ok(None)
                }
            }
        };
        match apply() {
            Ok(lease) => {
                self.lease = lease;
                self.active = name.map(String::from);
                self.index = unsafe { libc::if_nametoindex(c"lab0".as_ptr()) };
                self.waiting = None;
                Ok(())
            }
            Err(error) => {
                if self.lease.is_some()
                    && (name.is_none()
                        || self
                            .lease
                            .as_ref()
                            .is_some_and(|l| l.expires <= Instant::now()))
                {
                    self.expire()?;
                    return Err(error);
                }
                let previous = self.config(self.active());
                if let Err(rollback) = self.configure(previous) {
                    self.dns.switch(None);
                    self.lease = None;
                    self.active = None;
                    return Err(format!(
                        "{error}. Recovery failed: {rollback}. Restart the isolated lab."
                    ));
                }
                Err(format!("{error}. Previous configuration restored."))
            }
        }
    }
    fn expire(&mut self) -> Result<()> {
        self.lease = None;
        self.active = None;
        self.configure(None)
    }
    fn renew(&mut self) -> Result<()> {
        let lease = self.lease.as_ref().ok_or("No active DHCP lease")?;
        if lease.expires <= Instant::now() {
            self.expire()?;
            return Err("DHCP lease expired".into());
        }
        match lease.renew() {
            Ok(Some(next)) => {
                if next.config.zone.gateway != lease.config.zone.gateway
                    || next.config.address != lease.config.address
                {
                    if let Err(e) = self.configure(Some(&next.config)) {
                        self.expire()?;
                        return Err(e);
                    }
                } else if next.config.zone.server != lease.config.zone.server {
                    self.dns.switch(Some(next.config.zone))
                }
                self.lease = Some(next);
                Ok(())
            }
            Ok(None) => {
                self.expire()?;
                Err("Lease rejected and address removed".into())
            }
            Err(e) => {
                let now = Instant::now();
                let lease = self.lease.as_mut().unwrap();
                let limit = if now < lease.rebind {
                    lease.rebind
                } else {
                    lease.expires
                };
                let left = limit.saturating_duration_since(now);
                lease.next = limit.min(now + (left / 2).max(Duration::from_secs(1)));
                if now >= lease.expires {
                    self.expire()?
                }
                Err(e)
            }
        }
    }
    pub(crate) fn deadline(&self) -> Option<Instant> {
        self.lease.as_ref().map(|l| l.next)
    }
    pub(crate) fn tick(&mut self) {
        if self.deadline().is_some_and(|at| at <= Instant::now())
            && let Err(e) = self.renew()
        {
            eprintln!("Lease update: {e}")
        }
    }
    pub fn waiting(&self) -> Option<&str> {
        self.waiting.as_deref()
    }
    pub(crate) fn link_event(&mut self) -> Result<bool> {
        if self.active.is_none() && self.waiting.is_none() {
            return Ok(false);
        }
        let index = unsafe { libc::if_nametoindex(c"lab0".as_ptr()) };
        if index == 0 || index != self.index {
            self.dns.switch(None);
            self.lease = None;
            self.active = None;
            self.waiting = None;
            return Ok(true);
        }
        let Some(link) = links::snapshot(true)?
            .into_iter()
            .find(|d| d.name == "lab0")
        else {
            return Ok(false);
        };
        if !link.up || !link.running {
            if self.active.is_none() {
                return Ok(false);
            }
            self.waiting = self.active.take();
            self.lease = None;
            self.configure(None)?;
            if link.up {
                self.ip(&["link", "set", "lab0", "up"])?
            }
            return Ok(true);
        }
        if let Some(name) = self.waiting.take() {
            if let Err(e) = self.change(Some(&name)) {
                eprintln!("Reconnect failed: {e}")
            }
            return Ok(true);
        }
        Ok(false)
    }
    pub fn ready(&self) -> Result<String> {
        let p = self.config(self.active()).ok_or("No active lab profile")?;
        self.verify(Some(p))?;
        self.dns.probe(p.zone.link)?;
        Ok(format!(
            "{} ready · lab0 and local DNS verified · Internet untested\n",
            self.active()
        ))
    }
    pub fn address(&self, name: &str) -> Option<(&str, Ipv4Addr, Option<Ipv4Addr>)> {
        let p = self.config(name)?;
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
    fn commit(
        &mut self,
        next: BTreeMap<String, Profile>,
        action: &str,
        name: &str,
    ) -> Result<String> {
        let status = if let Some(store) = &mut self.store {
            match store
                .save(&next)
                .map_err(|e| format!("No profile change saved: {e}"))?
            {
                Some(e) => format!("changed on disk, durability uncertain ({e})"),
                None => "saved on disk".to_owned(),
            }
        } else {
            "this lab session only".to_owned()
        };
        self.profiles = next;
        Ok(format!("{action} {name} · {status}.\n"))
    }
    pub fn describe(&self, name: &str) -> Result<String> {
        let p = self.profiles.get(name).ok_or("Unknown profile")?;
        let fields = p.fields(name);
        let mut out = format!(
            "storage  {}\n",
            if self.store.is_some() {
                "persistent"
            } else {
                "session"
            }
        );
        for pair in fields.split('\t').collect::<Vec<_>>().chunks_exact(2) {
            out += &format!("{}  {}\n", pair[0], pair[1]);
        }
        if name == self.active()
            && let Some(lease) = &self.lease
        {
            out += &format!(
                "lease.address  {}\nlease.server  {}\nlease.remaining  {}s\n",
                lease.config.address,
                lease.server,
                lease
                    .expires
                    .saturating_duration_since(Instant::now())
                    .as_secs()
            );
        }
        Ok(out)
    }
    pub fn run(&mut self, args: &[&str]) -> Result<String> {
        match args {
            ["add", fields @ ..] => {
                let (name, p) = profile(fields)?;
                if self.profiles.len() >= store::LIMIT || self.profiles.contains_key(name) {
                    return Err("Duplicate profile or profile limit reached".into());
                }
                let mut next = self.profiles.clone();
                next.insert(name.into(), p);
                self.commit(next, "Added", name)
            }
            ["vpn", rest @ ..] => self.vpn(rest),
            ["wifi", rest @ ..] => wifi::run(rest),
            ["connect", "lab0"] => {
                if self.active.is_some() {
                    return self.ready();
                }
                let name = self
                    .waiting
                    .clone()
                    .or_else(|| {
                        (self.profiles.len() == 1).then(|| self.names().next().unwrap().to_owned())
                    })
                    .ok_or("Choose a saved profile with connection up NAME")?;
                self.change(Some(&name))?;
                Ok(format!("Connected {name}.\n"))
            }
            ["disconnect", "lab0"] => {
                self.change(None)?;
                Ok("Disconnected lab0. Automatic reconnect cancelled.\n".into())
            }
            ["renew", name] if self.active() == *name => {
                self.renew()?;
                Ok(format!("Renewed {name}.\n"))
            }
            ["up", name] => {
                self.change(Some(name))?;
                Ok(format!("Activated {name} on lab0.\n"))
            }
            ["down", name]
                if self.active.as_deref() == Some(name) || self.waiting() == Some(name) =>
            {
                self.change(None)?;
                Ok(format!("Disconnected {name}.\n"))
            }
            ["delete", name] if self.active() != *name && self.profiles.contains_key(*name) => {
                let mut next = self.profiles.clone();
                next.remove(*name);
                let message = self.commit(next, "Deleted", name)?;
                if self.waiting() == Some(name) {
                    self.waiting = None
                }
                Ok(message)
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
