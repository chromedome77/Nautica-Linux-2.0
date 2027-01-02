use crate::{
    Lab, Result,
    links::{self, Link},
};
use std::{fmt::Write, io::Read};

pub struct Manager {
    lab: Option<Lab>,
    token: String,
}
fn table(headers: &[&str], rows: Vec<Vec<String>>, fields: &str, terse: bool) -> Result<String> {
    let columns = if fields.is_empty() || fields == "ALL" {
        (0..headers.len()).collect()
    } else {
        fields
            .split(',')
            .map(|name| {
                headers
                    .iter()
                    .position(|&h| h == name)
                    .ok_or_else(|| format!("Unknown field {name}. Choose {}", headers.join(", ")))
            })
            .collect::<Result<Vec<_>>>()?
    };
    let mut data = Vec::new();
    if !terse {
        data.push(headers.iter().map(|s| s.to_string()).collect())
    }
    data.extend(rows);
    let mut out = String::new();
    let widths: Vec<_> = columns
        .iter()
        .map(|&i| data.iter().map(|r| r[i].chars().count()).max().unwrap_or(0))
        .collect();
    for row in data {
        for (n, &i) in columns.iter().enumerate() {
            if n > 0 {
                out.push_str(if terse { ":" } else { "  " })
            }
            if terse {
                out.push_str(&row[i].replace('\\', "\\\\").replace(':', "\\:"))
            } else if n + 1 == columns.len() {
                out.push_str(&row[i])
            } else {
                write!(out, "{:<width$}", row[i], width = widths[n]).unwrap()
            }
        }
        out.push('\n')
    }
    Ok(out)
}
fn token() -> Result<String> {
    let mut bytes = [0u8; 12];
    std::fs::File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut bytes))
        .map_err(|e| e.to_string())?;
    Ok(bytes.map(|n| format!("{n:02x}")).concat())
}
impl Manager {
    pub fn new(lab: Option<Lab>) -> Result<Self> {
        Ok(Self {
            lab,
            token: token()?,
        })
    }
    pub fn link_event(&mut self) -> Result<()> {
        if let Some(lab) = self.lab.as_mut()
            && lab.link_event()?
        {
            self.token = token()?
        }
        Ok(())
    }
    pub fn timer(&mut self) -> Result<i32> {
        if let Some(lab) = self.lab.as_mut()
            && let Some(deadline) = lab.deadline()
        {
            if deadline <= std::time::Instant::now() {
                self.token = token()?;
                lab.tick()
            }
            if let Some(at) = lab.deadline() {
                return Ok(at
                    .saturating_duration_since(std::time::Instant::now())
                    .as_millis()
                    .clamp(1, i32::MAX as u128) as i32);
            }
        }
        Ok(-1)
    }
    fn change(&mut self, args: &[&str]) -> Result<String> {
        let lab = self
            .lab
            .as_mut()
            .ok_or("Observer is read-only. Live changes disabled.")?;
        self.token = token()?;
        lab.run(args)
    }
    fn native(&self, links: &[Link], note: &str) -> String {
        let radio = if links.iter().any(|d| d.wifi && d.up) {
            "on"
        } else if links.iter().any(|d| d.wifi) {
            "off"
        } else {
            "absent"
        };
        let mut out = format!(
            "status\t{}\t{}\t{}\t{}\n",
            self.token,
            radio,
            u8::from(self.lab.is_some()),
            note.replace(['\n', '\t', '\r'], " ")
        );
        for d in links
            .iter()
            .filter(|d| !d.loopback && (self.lab.is_none() || d.name == "lab0"))
        {
            let kind = match d.kind() {
                "wifi" => "Wi-Fi",
                "ethernet" => "Ethernet",
                "bridge" => "Bridge",
                "bond" => "Bond",
                "vlan" => "VLAN",
                "wireguard" => "WireGuard",
                "tun" => "Tunnel",
                _ => "Other",
            };
            let mut service = |id: &str, name: &str, active: bool| {
                writeln!(
                    out,
                    "service\t{id}\t{name}\t{kind}\nvalue\tdevice\t{}\nvalue\tstate\t{}",
                    d.name,
                    if active { "Connected" } else { "Disconnected" }
                )
                .unwrap();
                for (key, val) in [("actualMTU", &d.mtu), ("speed", &d.speed)] {
                    if !val.is_empty() {
                        writeln!(out, "value\t{key}\t{val}").unwrap()
                    }
                }
                if active {
                    if d.metric().is_some() {
                        out.push_str("value\tdefaultRoute\t1\n")
                    }
                    for v in 0..2 {
                        let suffix = 4 + 2 * v;
                        if let Some(ip) = d.addrs[v].first() {
                            writeln!(out, "value\tactive{suffix}\t{ip}").unwrap()
                        }
                        if !d.gateway(v).is_empty() {
                            writeln!(out, "value\tgateway{suffix}\t{}", d.gateway(v)).unwrap()
                        }
                    }
                }
            };
            if let Some(lab) = &self.lab
                && lab.names().next().is_some()
            {
                for name in lab.names() {
                    service(name, name, d.connected() && name == lab.active())
                }
            } else {
                service(&format!("device:{}", d.name), &d.name, d.connected())
            }
        }
        out
    }
    pub fn run(&mut self, mut args: &[&str]) -> Result<String> {
        let (mut terse, mut fields) = (false, String::new());
        loop {
            match args {
                ["-t" | "--terse", rest @ ..] => {
                    terse = true;
                    args = rest
                }
                ["-f" | "--fields", names, rest @ ..] => {
                    fields = names.to_ascii_uppercase();
                    args = rest
                }
                _ => break,
            }
        }
        let lab = self.lab.is_some();
        if (terse || !fields.is_empty())
            && !matches!(
                args,
                ["device" | "dev"]
                    | ["device" | "dev", "status"]
                    | ["general"]
                    | ["general", "status"]
                    | ["connection" | "con", "show"]
            )
        {
            return Err("Use -t and -f with status or connection show".into());
        }
        let mut note = String::new();
        match args {
            ["native", version, action @ ("up" | "down"), name] => {
                if self.token != *version || !lab {
                    return Err("Stale or read-only snapshot".into());
                }
                note = self.change(&[action, name])?;
            }
            ["connection" | "con", "show"] => {
                let session = self
                    .lab
                    .as_ref()
                    .ok_or("Observer cannot read saved profiles")?;
                let rows = session
                    .names()
                    .map(|name| {
                        vec![
                            name.into(),
                            "ethernet".into(),
                            if session.active() == name {
                                "lab0".into()
                            } else {
                                String::new()
                            },
                        ]
                    })
                    .collect();
                return table(&["NAME", "TYPE", "DEVICE"], rows, &fields, terse);
            }
            ["connection" | "con", "show", name] => {
                return self
                    .lab
                    .as_ref()
                    .ok_or("Observer cannot read saved profiles")?
                    .describe(name);
            }
            ["dev" | "device", "wifi", ..] => return self.change(&args[1..]),
            ["vpn", ..] => return self.change(args),
            ["ready"] => return self.lab.as_ref().ok_or("Readiness is lab-only")?.ready(),
            ["dns", rest @ ..] => {
                return self
                    .lab
                    .as_ref()
                    .ok_or("DNS available only in a private lab")?
                    .dns
                    .command(rest);
            }
            [
                "dev" | "device",
                action @ ("connect" | "disconnect"),
                "lab0",
            ] => return self.change(&[action, "lab0"]),
            ["connection" | "con", rest @ ..] => return self.change(rest),
            _ => {}
        }
        let links = links::snapshot(lab)?;
        let connected = links.iter().any(|l| !l.loopback && l.connected());
        let default = links
            .iter()
            .find(|l| l.connected() && !l.loopback && l.metric().is_some());
        match args {
            ["general"] | ["general", "status"] => table(
                &["STATE", "CONNECTIVITY", "MODE"],
                vec![vec![
                    if connected {
                        "connected"
                    } else {
                        "disconnected"
                    }
                    .into(),
                    "unknown".into(),
                    if lab { "isolated lab" } else { "read only" }.into(),
                ]],
                &fields,
                terse,
            ),
            ["device" | "dev"] | ["device" | "dev", "status"] => {
                let rows = links
                    .iter()
                    .map(|d| {
                        vec![
                            d.name.clone(),
                            d.kind().into(),
                            d.state().into(),
                            self.lab
                                .as_ref()
                                .filter(|_| d.name == "lab0")
                                .map_or("", Lab::active)
                                .into(),
                        ]
                    })
                    .collect();
                table(
                    &["DEVICE", "TYPE", "STATE", "CONNECTION"],
                    rows,
                    &fields,
                    terse,
                )
            }
            ["device" | "dev", "show", ..] if args.len() <= 3 => {
                let mut out = String::new();
                for l in links
                    .iter()
                    .filter(|d| args.get(2).is_none_or(|&name| name == d.name))
                {
                    for (key, val) in [
                        ("GENERAL.DEVICE", l.name.as_str()),
                        ("GENERAL.TYPE", l.kind()),
                        ("GENERAL.STATE", l.state()),
                        ("GENERAL.MTU", &l.mtu),
                        ("RX.BYTES", &l.rx),
                        ("TX.BYTES", &l.tx),
                    ] {
                        if !val.is_empty() {
                            writeln!(out, "{key:<22} {val}").unwrap()
                        }
                    }
                    for v in 0..2 {
                        let proto = 4 + v * 2;
                        for (i, addr) in l.addrs[v].iter().enumerate() {
                            writeln!(
                                out,
                                "{:<22} {addr}",
                                format!("IP{proto}.ADDRESS[{}]", i + 1)
                            )
                            .unwrap()
                        }
                        if let Some((metric, gw)) = &l.routes[v] {
                            writeln!(
                                out,
                                "{:<22} {gw}\n{:<22} {metric}",
                                format!("IP{proto}.GATEWAY"),
                                format!("IP{proto}.METRIC")
                            )
                            .unwrap()
                        }
                    }
                }
                if out.is_empty() {
                    return Err("Device not found".into());
                }
                Ok(out)
            }
            ["diagnose"] => {
                let mut out = String::from(if lab {
                    "Isolated lab · virtual adapter only\n"
                } else {
                    "Read only · live control disabled\n"
                });
                if let Some(d) = default {
                    writeln!(
                        out,
                        "Default route on {} · metric {}",
                        d.name,
                        d.metric().unwrap()
                    )
                    .unwrap()
                } else {
                    out.push_str("No active default route in the main table.\n")
                }
                for l in links
                    .iter()
                    .filter(|d| !d.loopback && (self.lab.is_none() || d.name == "lab0"))
                {
                    let msg = if !l.up {
                        "administratively down"
                    } else if !l.running {
                        "no carrier"
                    } else if !l.connected() {
                        "waiting for an address"
                    } else {
                        "link and address present"
                    };
                    writeln!(out, "{} · {msg}", l.name).unwrap()
                }
                if let Some(name) = self.lab.as_ref().and_then(Lab::waiting) {
                    writeln!(out, "Waiting for carrier to reconnect {name}.").unwrap()
                }
                out.push_str("No probes sent. DNS and Internet reachability untested.\n");
                Ok(out)
            }
            ["native"] | ["native", _, "up" | "down", _] => Ok(self.native(&links, &note)),
            _ => Err("Unsupported command. See --help. Host control is disabled.".into()),
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn field_validation() {
        assert_eq!(
            table(
                &["A", "B"],
                vec![vec!["n:x".into(), "y".into()]],
                "B,A",
                true
            )
            .unwrap(),
            "y:n\\:x\n"
        );
        assert!(table(&["A"], vec![], "B", false).is_err());
    }
    #[test]
    fn observer_cannot_mutate() {
        let mut m = Manager::new(None).unwrap();
        let token = m.token.clone();
        for args in [
            &["connection", "up", "a"][..],
            &["native", &token, "down", "a"],
            &["radio", "wifi", "off"],
            &["networking", "off"],
        ] {
            assert!(m.run(args).is_err())
        }
    }
}
