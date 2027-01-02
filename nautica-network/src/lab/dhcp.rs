use super::{Config, Profile, profile};
use crate::Result;
use std::{
    collections::BTreeMap,
    fs::File,
    io::{self, Read},
    net::{Ipv4Addr, UdpSocket},
    os::fd::AsRawFd,
    time::{Duration, Instant},
};

const BROADCAST: Ipv4Addr = Ipv4Addr::BROADCAST;
const COOKIE: [u8; 4] = [99, 130, 83, 99];

#[derive(Debug)]
pub(super) struct Lease {
    pub config: Config,
    pub server: Ipv4Addr,
    pub next: Instant,
    pub rebind: Instant,
    pub expires: Instant,
}
struct Exchange {
    socket: UdpSocket,
    mac: [u8; 6],
    id: [u8; 4],
}
struct Reply {
    kind: u8,
    server: Ipv4Addr,
    address: Ipv4Addr,
    options: BTreeMap<u8, Vec<u8>>,
}

fn ip(b: &[u8]) -> Option<Ipv4Addr> {
    Some(Ipv4Addr::from(<[u8; 4]>::try_from(b).ok()?))
}
fn parse(b: &[u8], mac: &[u8; 6], id: &[u8; 4]) -> Option<Reply> {
    if b.len() < 241
        || b.len() > 1500
        || b[..3] != [2, 1, 6]
        || &b[4..8] != id
        || &b[28..34] != mac
        || b[236..240] != COOKIE
    {
        return None;
    }
    let mut i = 240;
    let mut options = BTreeMap::new();
    loop {
        let code = *b.get(i)?;
        i += 1;
        match code {
            0 => continue,
            255 => break,
            52 => return None,
            _ => {}
        }
        let n = *b.get(i)? as usize;
        i += 1;
        if options.insert(code, b.get(i..i + n)?.to_vec()).is_some() {
            return None;
        }
        i += n;
    }
    let [kind] = *options.get(&53)?.as_slice() else {
        return None;
    };
    let server = ip(options.get(&54)?)?;
    if server.is_loopback() || server.octets()[0] == 0 || server.octets()[0] >= 224 {
        return None;
    }
    Some(Reply {
        kind,
        server,
        address: ip(&b[16..20])?,
        options,
    })
}

impl Reply {
    fn lease(&self, start: Instant) -> Result<Lease> {
        let seconds = |k| {
            self.options
                .get(&k)
                .and_then(|v| v.as_slice().try_into().ok())
                .map(u32::from_be_bytes)
        };
        let life = seconds(51)
            .filter(|s| *s >= 4)
            .ok_or("Missing or too short DHCP lease")?;
        let mask = seconds(1).ok_or("Missing DHCP subnet mask")?;
        let bits = mask.leading_ones();
        if mask != u32::MAX.checked_shl(32 - bits).unwrap_or(0) {
            return Err("Non-contiguous DHCP mask".into());
        }
        let address = format!("{}/{bits}", self.address);
        let mut args = vec![
            "type",
            "ethernet",
            "ifname",
            "lab0",
            "con-name",
            "Lease",
            "ipv4.method",
            "manual",
            "ipv4.addresses",
            &address,
        ];
        let mut options = vec![];
        for (k, name) in [(3, "ipv4.gateway"), (6, "ipv4.dns")] {
            if let Some(bytes) = self.options.get(&k) {
                if bytes.len() % 4 != 0 || bytes.is_empty() {
                    return Err("Invalid DHCP address list".into());
                }
                let value = ip(&bytes[..4]).unwrap();
                if value.is_loopback() {
                    return Err("Loopback DHCP option".into());
                }
                options.push((name, value.to_string()));
            }
        }
        for (name, value) in &options {
            args.extend([*name, value])
        }
        let Profile::Manual(config) = profile(&args)?.1 else {
            unreachable!()
        };
        let t1 = seconds(58).unwrap_or(life / 2);
        let t2 = seconds(59).unwrap_or((life as u64 * 7 / 8) as u32);
        if !(0 < t1 && t1 < t2 && t2 < life) {
            return Err("Invalid DHCP lease timers".into());
        }
        let at = |s: u32| start + Duration::from_secs(s as u64);
        Ok(Lease {
            config,
            server: self.server,
            next: at(t1),
            rebind: at(t2),
            expires: at(life),
        })
    }
}
impl Exchange {
    fn new() -> io::Result<Self> {
        let socket = UdpSocket::bind(("0.0.0.0", 68))?;
        socket.set_broadcast(true)?;
        socket.set_write_timeout(Some(Duration::from_millis(200)))?;
        let mut id = [0; 4];
        File::open("/dev/urandom")?.read_exact(&mut id)?;
        let mut mac = [0; 6];
        // This interface exists only in Lab's previously verified network namespace.
        unsafe {
            let fd = socket.as_raw_fd();
            let ifname = c"lab0";
            if libc::setsockopt(
                fd,
                libc::SOL_SOCKET,
                libc::SO_BINDTODEVICE,
                ifname.as_ptr().cast(),
                5,
            ) != 0
            {
                return Err(io::Error::last_os_error());
            }
            let mut req: libc::ifreq = std::mem::zeroed();
            for (n, b) in req.ifr_name.iter_mut().zip(b"lab0") {
                *n = *b as libc::c_char
            }
            if libc::ioctl(fd, libc::SIOCGIFHWADDR, &mut req) != 0 {
                return Err(io::Error::last_os_error());
            }
            for (n, b) in mac.iter_mut().zip(req.ifr_ifru.ifru_hwaddr.sa_data) {
                *n = b as u8
            }
        }
        Ok(Self { socket, mac, id })
    }
    fn send(
        &self,
        kind: u8,
        ciaddr: Ipv4Addr,
        to: Ipv4Addr,
        offer: Option<&Reply>,
    ) -> io::Result<()> {
        let mut b = vec![0; 236];
        b[..3].copy_from_slice(&[1, 1, 6]);
        b[4..8].copy_from_slice(&self.id);
        if ciaddr.is_unspecified() {
            b[10] = 128
        }
        b[12..16].copy_from_slice(&ciaddr.octets());
        b[28..34].copy_from_slice(&self.mac);
        b.extend(COOKIE);
        b.extend([53, 1, kind, 61, 7, 1]);
        b.extend(self.mac);
        if let Some(o) = offer {
            b.extend([50, 4]);
            b.extend(o.address.octets());
            b.extend([54, 4]);
            b.extend(o.server.octets())
        }
        if kind == 7 {
            b.extend([54, 4]);
            b.extend(to.octets())
        } else {
            b.extend([55, 6, 1, 3, 6, 51, 58, 59])
        }
        b.push(255);
        b.resize(300, 0);
        self.socket.send_to(&b, (to, 67))?;
        Ok(())
    }
    fn receive(
        &self,
        kind: u8,
        server: Option<Ipv4Addr>,
        address: Option<Ipv4Addr>,
    ) -> Result<Option<Reply>> {
        let until = Instant::now() + Duration::from_millis(500);
        let mut buf = [0; 1501];
        while let Some(left) = until.checked_duration_since(Instant::now()) {
            self.socket
                .set_read_timeout(Some(left))
                .map_err(|e| e.to_string())?;
            let (n, from) = self
                .socket
                .recv_from(&mut buf)
                .map_err(|e| format!("DHCP response unavailable: {e}"))?;
            if from.port() != 67 {
                continue;
            }
            let Some(reply) = parse(&buf[..n], &self.mac, &self.id) else {
                continue;
            };
            if server.is_some_and(|s| s != reply.server) || from.ip() != reply.server {
                continue;
            }
            if kind == 5 && reply.kind == 6 {
                return Ok(None);
            }
            if reply.kind == kind && address.is_none_or(|ip| ip == reply.address) {
                return Ok(Some(reply));
            }
        }
        Err("No matching DHCP response".into())
    }
}
pub(super) fn acquire() -> Result<Lease> {
    let x = Exchange::new().map_err(|e| e.to_string())?;
    x.send(1, Ipv4Addr::UNSPECIFIED, BROADCAST, None)
        .map_err(|e| format!("DHCP discover: {e}"))?;
    let offer = x.receive(2, None, None)?.ok_or("Missing offer")?;
    let start = Instant::now();
    x.send(3, Ipv4Addr::UNSPECIFIED, BROADCAST, Some(&offer))
        .map_err(|e| e.to_string())?;
    x.receive(5, Some(offer.server), Some(offer.address))?
        .ok_or("DHCP request rejected")?
        .lease(start)
}

impl Lease {
    pub fn renew(&self) -> Result<Option<Self>> {
        let x = Exchange::new().map_err(|e| e.to_string())?;
        let now = Instant::now();
        let server = (now < self.rebind).then_some(self.server);
        x.send(3, self.config.zone.link, server.unwrap_or(BROADCAST), None)
            .map_err(|e| e.to_string())?;
        x.receive(5, server, Some(self.config.zone.link))?
            .map(|r| r.lease(now))
            .transpose()
    }
    pub fn release(&self) {
        if let Ok(x) = Exchange::new() {
            let _ = x.send(7, self.config.zone.link, self.server, None);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn invalid_leases() {
        let mut p = vec![0; 236];
        p[..3].copy_from_slice(&[2, 1, 6]);
        p[16..20].copy_from_slice(&[192, 0, 2, 9]);
        p.extend(COOKIE);
        p.extend([
            53, 1, 5, 54, 4, 192, 0, 2, 1, 1, 4, 255, 255, 255, 0, 51, 4, 0, 0, 0, 8, 255,
        ]);
        let now = Instant::now();
        let r = parse(&p, &[0; 6], &[0; 4]).unwrap();
        let l = r.lease(now).unwrap();
        assert_eq!(l.next - now, Duration::from_secs(4));
        assert_eq!(l.rebind - now, Duration::from_secs(7));
        for i in 0..p.len() {
            assert!(parse(&p[..i], &[0; 6], &[0; 4]).is_none())
        }
        assert!(parse(&p, &[1; 6], &[0; 4]).is_none());
        assert!(parse(&p, &[0; 6], &[1; 4]).is_none());
        p[252] = 1;
        assert!(parse(&p, &[0; 6], &[0; 4]).unwrap().lease(now).is_err());
    }
}
