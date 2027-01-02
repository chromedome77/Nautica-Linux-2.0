use super::Lab;
use crate::Result;
use std::process::Command;

impl Lab {
    pub(super) fn vpn(&mut self, args: &[&str]) -> Result<String> {
        if !super::guest("vpn") {
            return Err("VPN requires the private WireGuard guest".into());
        }
        match args {
            ["up"] if !self.tunnel => {
                self.ready()?;
                self.ip(&["link", "add", "wg-lab", "type", "wireguard"])?;
                if let Err(e) = self.ip(&["link", "add", "wg-peer", "type", "wireguard"]) {
                    let _ = self.ip(&["link", "delete", "wg-lab"]);
                    return Err(e);
                }
                let setup = || -> Result<()> {
                    if !Command::new("/opt/tunnel")
                        .env_clear()
                        .status()
                        .is_ok_and(|s| s.success())
                    {
                        return Err("WireGuard peer setup failed".into());
                    }
                    self.ip(&["address", "add", "198.51.100.1/30", "dev", "wg-lab"])?;
                    self.ip(&["link", "set", "wg-lab", "up"])
                };
                if let Err(e) = setup() {
                    for dev in ["wg-lab", "wg-peer"] {
                        let _ = self.ip(&["link", "delete", dev]);
                    }
                    return Err(e);
                }
                self.tunnel = true;
                self.dns.tunnel(true);
                Ok("WireGuard configured · vpn.test requires DNS over TLS.\n".into())
            }
            ["down"] if self.tunnel => {
                self.dns.tunnel(false);
                self.ip(&["link", "delete", "wg-lab"])?;
                self.tunnel = false;
                Ok("WireGuard disconnected · vpn.test blocked.\n".into())
            }
            ["status"] => Ok(if self.tunnel {
                "WireGuard configured · TLS required\n"
            } else {
                "Disconnected\n"
            }
            .into()),
            _ => Err("Use vpn status, up or down for the current guest state".into()),
        }
    }
}
