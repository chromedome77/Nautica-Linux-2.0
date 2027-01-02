mod wire;
use crate::Result;
use std::{
    collections::HashMap,
    fs::File,
    io::{self, Read, Write},
    net::{IpAddr, Ipv4Addr, Ipv6Addr, TcpListener, TcpStream, UdpSocket},
    sync::{Arc, Mutex},
    thread,
    time::{Duration, Instant},
};
use wire::{Answer, EMPTY, FAILURE, NXDOMAIN, Question, REFUSED};

const STUB_IP: Ipv4Addr = Ipv4Addr::new(127, 0, 0, 53);

const TIMEOUT: Duration = Duration::from_millis(400);

#[derive(Debug, Clone, Copy)]
pub(crate) struct Zone {
    pub link: Ipv4Addr,
    pub gateway: Option<Ipv4Addr>,
    pub v6: Option<Ipv6Addr>,
    pub server: Option<Ipv4Addr>,
}

#[derive(Default)]
struct State {
    zone: Option<Zone>,
    cache: HashMap<Question, (Vec<IpAddr>, Instant)>,
    hits: u64,
    forwarded: u64,
    failures: u64,
    tunnel: bool,
    provider_tls: bool,
    encrypted: u64,
}

fn ask(q: &Question, server: Ipv4Addr) -> io::Result<Answer> {
    let mut id = [0; 2];
    File::open("/dev/urandom")?.read_exact(&mut id)?;
    let packet = q.packet(id);
    let sock = UdpSocket::bind("0.0.0.0:0")?;
    sock.set_read_timeout(Some(if server == STUB_IP {
        TIMEOUT * 3
    } else {
        TIMEOUT
    }))?;
    sock.set_write_timeout(Some(TIMEOUT))?;
    sock.connect((server, 53))?;
    sock.send(&packet)?;
    let mut b = [0; 513];
    let n = sock.recv(&mut b)?;
    let mut response = b[..n].to_vec();
    if wire::matches_question(&packet, &response) && response[2] & 2 != 0 {
        let mut stream = TcpStream::connect_timeout(&(server, 53).into(), TIMEOUT)?;
        stream.set_write_timeout(Some(TIMEOUT))?;
        stream.set_read_timeout(Some(TIMEOUT))?;
        stream.write_all(&(packet.len() as u16).to_be_bytes())?;
        stream.write_all(&packet)?;
        let mut size = [0; 2];
        stream.read_exact(&mut size)?;
        let size = u16::from_be_bytes(size) as usize;
        if size > 4096 {
            return Err(io::ErrorKind::InvalidData.into());
        }
        response.resize(size, 0);
        stream.read_exact(&mut response)?;
    }
    wire::read_answer(&packet, &response).ok_or(io::ErrorKind::InvalidData.into())
}

fn encrypted(q: &Question, target: &str) -> io::Result<Answer> {
    use std::process::{Command, Stdio};
    let mut id = [0; 2];
    File::open("/dev/urandom")?.read_exact(&mut id)?;
    let packet = q.packet(id);
    let mut child = Command::new("/opt/dot")
        .arg(target)
        .env_clear()
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let sent = child.stdin.take().unwrap().write_all(&packet);
    let output = child.wait_with_output()?;
    sent?;
    if !output.status.success() {
        return Err(io::Error::other("TLS failed"));
    }
    wire::read_answer(&packet, &output.stdout).ok_or(io::ErrorKind::InvalidData.into())
}
enum Route {
    Provider,
    Tunnel,
    Local(Answer),
    Upstream(Ipv4Addr),
    Blocked,
}
impl State {
    fn route(&self, q: &Question) -> Route {
        let Some(z) = self.zone else {
            return Route::Blocked;
        };
        let name = q.name.as_str();
        if !name.ends_with(".test") {
            return Route::Blocked;
        }
        if !matches!(q.kind, 1 | 28) {
            return Route::Local(Answer::Error(4));
        }
        if wire::private(name) {
            return if self.tunnel {
                Route::Tunnel
            } else {
                Route::Blocked
            };
        }
        let ip = match (name, q.kind) {
            ("link.nautica.test", 1) => Some(z.link.into()),
            ("link.nautica.test", 28) => z.v6.map(IpAddr::V6),
            ("gateway.nautica.test", 1) => z.gateway.map(IpAddr::V4),
            ("gateway.nautica.test", 28) => None,
            _ if name == "nautica.test" || name.ends_with(".nautica.test") => {
                return Route::Local(NXDOMAIN);
            }
            _ if self.provider_tls => return Route::Provider,
            _ => return z.server.map_or(Route::Blocked, Route::Upstream),
        };
        Route::Local(ip.map_or(EMPTY, |ip| Answer::Addresses(vec![ip], 0)))
    }
    fn answer(&mut self, q: Question) -> Answer {
        let route = self.route(&q);
        match route {
            Route::Local(a) => return a,
            Route::Blocked => return REFUSED,
            _ => {}
        };
        let now = Instant::now();
        if let Some((ips, until)) = self.cache.get(&q)
            && *until > now
        {
            self.hits += 1;
            return Answer::Addresses(ips.clone(), (*until - now).as_secs() as u32);
        }
        self.forwarded += 1;
        let result = match route {
            Route::Upstream(server) => ask(&q, server),
            Route::Tunnel | Route::Provider => {
                self.encrypted += 1;
                encrypted(
                    &q,
                    if matches!(route, Route::Provider) {
                        "provider"
                    } else {
                        "tunnel"
                    },
                )
            }
            _ => unreachable!(),
        }
        .unwrap_or(FAILURE);
        if let Answer::Addresses(ref ips, ttl @ 1..) = result {
            if self.cache.len() >= 128 {
                self.cache.retain(|_, (_, until)| *until > now);
                if self.cache.len() >= 128
                    && let Some(oldest) = self
                        .cache
                        .iter()
                        .min_by_key(|(_, (_, until))| *until)
                        .map(|(q, _)| q.clone())
                {
                    self.cache.remove(&oldest);
                }
            }
            self.cache
                .insert(q, (ips.clone(), now + Duration::from_secs(ttl.into())));
        } else if result == FAILURE {
            self.failures += 1
        }
        result
    }
    fn serve(&mut self, p: &[u8]) -> Option<Vec<u8>> {
        let (q, end) = wire::parse(p)?;
        Some(wire::reply(p, end, self.answer(q)))
    }
}

#[derive(Default)]
pub(crate) struct Resolver(Arc<Mutex<State>>);
impl Resolver {
    // Both sockets are created only after Lab verified a fresh network namespace.
    pub fn start(&self) -> io::Result<()> {
        self.0.lock().unwrap().provider_tls = crate::lab::guest("prelogin");
        let udp = UdpSocket::bind((STUB_IP, 53))?;
        let tcp = TcpListener::bind((STUB_IP, 53))?;
        let state = Arc::clone(&self.0);
        thread::Builder::new()
            .name("dns-udp".into())
            .spawn(move || {
                let mut buf = [0; 1233];
                while let Ok((n, from)) = udp.recv_from(&mut buf) {
                    if n < buf.len()
                        && from.ip().is_loopback()
                        && let Some(reply) = state.lock().unwrap().serve(&buf[..n])
                    {
                        let _ = udp.send_to(&reply, from);
                    }
                }
            })?;
        let state = Arc::clone(&self.0);
        thread::Builder::new()
            .name("dns-tcp".into())
            .spawn(move || {
                let mut buf = [0; 1232];
                while let Ok((mut s, from)) = tcp.accept() {
                    if !from.ip().is_loopback()
                        || s.set_read_timeout(Some(TIMEOUT)).is_err()
                        || s.set_write_timeout(Some(TIMEOUT)).is_err()
                    {
                        continue;
                    }
                    let mut len = [0; 2];
                    if s.read_exact(&mut len).is_err() {
                        continue;
                    }
                    let n = u16::from_be_bytes(len) as usize;
                    if n <= buf.len()
                        && s.read_exact(&mut buf[..n]).is_ok()
                        && let Some(reply) = state.lock().unwrap().serve(&buf[..n])
                    {
                        let _ = s
                            .write_all(&(reply.len() as u16).to_be_bytes())
                            .and_then(|_| s.write_all(&reply));
                    }
                }
            })?;
        Ok(())
    }
    pub fn tunnel(&self, enabled: bool) {
        let mut s = self.0.lock().unwrap();
        s.tunnel = enabled;
        s.cache.clear()
    }
    pub fn switch(&self, zone: Option<Zone>) {
        let mut state = self.0.lock().unwrap();
        state.zone = zone;
        state.cache.clear();
    }
    pub fn probe(&self, ip: Ipv4Addr) -> Result<()> {
        let q = Question::new("link.nautica.test", 1).unwrap();
        match ask(&q, STUB_IP) {
            Ok(Answer::Addresses(ips, _)) if ips == [IpAddr::V4(ip)] => Ok(()),
            _ => Err("The lab DNS stub did not confirm the active address".into()),
        }
    }
    pub fn command(&self, args: &[&str]) -> Result<String> {
        let question = |name: &str, kind: u16| Question::new(name, kind).ok_or("Invalid DNS name");
        match args {
            ["status"] | ["statistics"] => {
                let mut s = self.0.lock().unwrap();
                s.cache.retain(|_, (_, t)| *t > Instant::now());
                let mode = if s.zone.is_some() {
                    "active"
                } else {
                    "disconnected"
                };
                let server = if s.provider_tls {
                    String::from("guest provider · TLS only")
                } else {
                    s.zone
                        .and_then(|z| z.server)
                        .map_or("none".to_string(), |s| s.to_string())
                };
                Ok(format!(
                    "Lab DNS {mode} · {STUB_IP}:53 UDP/TCP\nLocal zone: nautica.test\n.test upstream: {server}\nCache entries: {}\nCache hits: {}\nUpstream requests: {}\nPlaintext requests: {}\nEncrypted requests: {}\nFailures: {}\n",
                    s.cache.len(),
                    s.hits,
                    s.forwarded,
                    s.forwarded - s.encrypted,
                    s.encrypted,
                    s.failures
                ))
            }
            ["flush-caches"] => {
                self.0.lock().unwrap().cache.clear();
                Ok("Lab DNS cache cleared.\n".into())
            }
            ["explain", name] => Ok(match self.0.lock().unwrap().route(&question(name, 1)?) {
                Route::Local(_) => "Local · active profile · no upstream request\n".into(),
                Route::Blocked => "Refused · no matching lab route · no upstream request\n".into(),
                Route::Provider => "Guest provider · authenticated TLS only\n".into(),
                Route::Tunnel => "WireGuard · vpn.test over authenticated TLS only\n".into(),
                Route::Upstream(s) => format!("Lab route · .test via {s} · no probe sent\n"),
            }),
            ["query", name] | ["query", name, "A" | "AAAA"] => {
                let q = question(name, if args.get(2) == Some(&"AAAA") { 28 } else { 1 })?;
                match ask(&q, STUB_IP).map_err(|e| format!("Lab DNS unavailable: {e}"))? {
                    Answer::Addresses(ips, ttl) => Ok(ips
                        .iter()
                        .map(|ip| format!("{}: {ip} · TTL {ttl}s\n", q.name))
                        .collect()),
                    EMPTY => Err("No address of that type".into()),
                    REFUSED => Err("Refused by lab DNS policy or disconnected".into()),
                    NXDOMAIN => Err("Name does not exist".into()),
                    _ => Err("Lookup failed".into()),
                }
            }
            _ => Err(
                "Use status, statistics, query NAME [A|AAAA], explain NAME or flush-caches".into(),
            ),
        }
    }
}
