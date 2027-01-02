mod dns;
mod lab;
mod links;
mod report;
pub use lab::Lab;
pub use report::Manager;

use std::{
    io::{self, Read, Write},
    net::Shutdown,
    os::{fd::AsRawFd, unix::net::UnixStream},
    time::Duration,
};

pub type Result<T> = std::result::Result<T, String>;
pub const HELP: &str = concat!("Nautica Network ", env!("CARGO_PKG_VERSION"), "  •  Highly Experimental
nmcli --socket PATH [-t] [-f FIELD,...] COMMAND
  general status              Link and route summary
  device status               Interface, type, state, profile
  device show [IFACE]         Address, gateway, MTU and counters
  diagnose                    Route and link checks, no packets sent
  native                      Swift Settings snapshot
  connection show [NAME]      List profiles or inspect saved settings
Lab only
  device connect|disconnect lab0  Reconnect or cancel automatic recovery
  device wifi rescan|list|status|security NAME|connect NAME|disconnect   Simulated radio guest only
  vpn up|status|down          WireGuard and DNS over TLS guest only
  ready                       Check active addresses, configured route and local DNS
  dns status|statistics|query NAME [A|AAAA]|explain NAME|flush-caches
  connection add type ethernet ifname lab0 con-name NAME ipv4.method manual ipv4.addresses CIDR [ipv4.gateway IP] [ipv6.addresses CIDR] [ipv4.dns IP]
  connection add type ethernet ifname lab0 con-name NAME ipv4.method auto
  connection up|down|renew|delete NAME
Live network changes are disabled.");

pub fn local_peer(s: &UnixStream) -> io::Result<()> {
    let mut cred = std::mem::MaybeUninit::<libc::ucred>::uninit();
    let mut size = size_of::<libc::ucred>() as libc::socklen_t;
    // Both ends must belong to the caller, including after the lab maps its own user.
    unsafe {
        if libc::getsockopt(
            s.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            cred.as_mut_ptr().cast(),
            &mut size,
        ) != 0
        {
            return Err(io::Error::last_os_error());
        }
        if size as usize != size_of::<libc::ucred>() || cred.assume_init().uid != libc::geteuid() {
            return Err(io::ErrorKind::PermissionDenied.into());
        }
    }
    s.set_read_timeout(Some(Duration::from_secs(3)))?;
    s.set_write_timeout(Some(Duration::from_secs(3)))
}
pub fn request(mut s: UnixStream, args: &[String]) -> Result<String> {
    local_peer(&s).map_err(|e| e.to_string())?;
    if args
        .iter()
        .any(|x| x.is_empty() || x.contains(char::is_control))
    {
        return Err("Invalid argument".into());
    }
    let packet = args.join("\t");
    if packet.len() > 4096 {
        return Err("Request too long".into());
    }
    s.write_all(packet.as_bytes())
        .and_then(|_| s.shutdown(Shutdown::Write))
        .map_err(|e| e.to_string())?;
    let mut data = String::new();
    s.take(1_048_577)
        .read_to_string(&mut data)
        .map_err(|e| e.to_string())?;
    if data.len() > 1_048_576 {
        return Err("Response too long".into());
    }
    if let Some(text) = data.strip_prefix("OK\n") {
        Ok(text.into())
    } else {
        Err(data
            .strip_prefix("ERROR\n")
            .unwrap_or("Incomplete response")
            .into())
    }
}
pub fn serve(mut s: UnixStream, manager: &mut Manager) -> io::Result<()> {
    local_peer(&s)?;
    let mut data = String::new();
    Read::by_ref(&mut s).take(4097).read_to_string(&mut data)?;
    if data.len() > 4096 || data.chars().any(|c| c.is_control() && c != '\t') {
        return s.write_all(b"ERROR\nInvalid request");
    }
    let args: Vec<_> = data.split('\t').collect();
    manager.timer().map_err(io::Error::other)?;
    match manager.run(&args) {
        Ok(text) => write!(s, "OK\n{text}"),
        Err(error) => write!(s, "ERROR\n{error}"),
    }
}
