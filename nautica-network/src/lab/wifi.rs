use crate::Result;
use std::{fs, io, os::unix::net::UnixDatagram, time::Duration};

fn control(command: &str) -> io::Result<String> {
    let local = format!("/run/lab/ctrl-{}", std::process::id());
    let socket = UnixDatagram::bind(&local)?;
    let result = (|| {
        socket.set_read_timeout(Some(Duration::from_millis(550)))?;
        socket.set_write_timeout(Some(Duration::from_millis(550)))?;
        socket.connect("/run/nautica-guest/wlan1")?;
        socket.send(command.as_bytes())?;
        let mut buffer = [0; 8192];
        let n = socket.recv(&mut buffer)?;
        if n == buffer.len() {
            return Err(io::ErrorKind::InvalidData.into());
        }
        String::from_utf8(buffer[..n].to_owned()).map_err(|_| io::ErrorKind::InvalidData.into())
    })();
    let _ = fs::remove_file(local);
    result
}

fn request(command: &str) -> Result<String> {
    let result = control(command).map_err(|e| format!("Guest supplicant unavailable: {e}"))?;
    if result.starts_with("FAIL")
        || result.starts_with("UNKNOWN")
        || result
            .chars()
            .any(|c| c.is_control() && c != '\t' && c != '\n')
    {
        return Err("Supplicant declined the request".into());
    }
    Ok(result)
}
pub(super) fn run(args: &[&str]) -> Result<String> {
    // No path supplied by callers can address a desktop control socket.
    if !super::guest("wifi") {
        return Err("Wi-Fi controls require the simulated radio guest".into());
    }
    match args {
        ["rescan"] => request("SCAN"),
        ["list"] => {
            let mut out = String::from("SSID\tMHz\tSIGNAL\tSECURITY\n");
            for row in request("SCAN_RESULTS")?.lines().skip(1) {
                if let [_, frequency, signal, flags, ssid] =
                    row.split('\t').collect::<Vec<_>>().as_slice()
                {
                    out += &format!("{ssid}\t{frequency}\t{signal}\t{flags}\n");
                }
            }
            Ok(out)
        }
        ["status"] => {
            let mut out = String::new();
            for row in request("STATUS")?.lines() {
                if matches!(
                    row.split_once('='),
                    Some(("ssid" | "wpa_state" | "key_mgmt" | "freq", _))
                ) {
                    out += row;
                    out.push('\n')
                }
            }
            Ok(out)
        }
        ["connect", ssid] => {
            let saved = request("LIST_NETWORKS")?;
            let ids: Vec<u32> = saved
                .lines()
                .skip(1)
                .filter_map(|row| {
                    let mut fields = row.split('\t');
                    let id = fields.next()?.parse().ok()?;
                    (fields.next()? == *ssid).then_some(id)
                })
                .collect();
            let [id] = ids.as_slice() else {
                return Err("Choose a unique saved guest network".into());
            };
            request(&format!("SELECT_NETWORK {id}"))?;
            Ok("Association requested. Check device wifi status.\n".into())
        }
        ["disconnect"] => request("DISCONNECT"),
        _ => Err("Use device wifi rescan, list, status, connect NAME or disconnect".into()),
    }
}
