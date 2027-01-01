use crate::{Result, accessible, line};
use std::{fs, os::unix::ffi::OsStrExt, path::Path};

pub struct Arc {
    pub status: String,
    pub devices: Vec<String>,
}
impl Arc {
    pub fn ready(&self) -> bool {
        self.devices.len() == 2
    }
    pub fn inspect(root: &Path) -> Self {
        match devices(root) {
            Ok(devices) => Self { devices, status: "Arc A380 + audio ready".into() },
            Err(error) => Self {
                devices: vec![],
                status: if error.is::<std::io::Error>() {
                    "Device isolation unavailable".into()
                } else {
                    error.to_string()
                },
            },
        }
    }
}
fn devices(root: &Path) -> Result<Vec<String>> {
    let mut gpu = vec![];
    let mut audio = vec![];
    let mut display = 0;
    for p in fs::read_dir(root.join("sys/bus/pci/devices"))? {
        let p = p?.path();
        match (line(p.join("vendor")).as_str(), line(p.join("device")).as_str()) {
            ("0x8086", "0x56a5") if line(p.join("class")).starts_with("0x03") => gpu.push(p),
            ("0x8086", "0x4f92") if line(p.join("class")) == "0x040300" => audio.push(p),
            ("0x10de", "0x2c02") if line(p.join("boot_vga")) == "1" && p.join("driver").exists() => display += 1,
            _ => (),
        }
    }
    let ([g], [a]) = (gpu.as_slice(), audio.as_slice()) else {
        return Err("No unique Arc A380 and audio pair".into());
    };
    if display != 1 {
        return Err("Host RTX display is unconfirmed".into());
    }
    if g.canonicalize()?.ancestors().nth(2) != a.canonicalize()?.ancestors().nth(2) || line(g.join("boot_vga")) != "0"
    {
        return Err("Arc may be a host display".into());
    }
    for key in ["subsystem_vendor", "subsystem_device"] {
        let id = line(g.join(key));
        if id.is_empty() || id != line(a.join(key)) {
            return Err("Different Arc board IDs".into());
        }
    }
    for flag in ["vfio/parameters/enable_unsafe_noiommu_mode", "vfio_iommu_type1/parameters/allow_unsafe_interrupts"]
    {
        let path = root.join("sys/module").join(flag);
        if path.try_exists()? && !matches!(line(path).as_str(), "N" | "0") {
            return Err("Unsafe VFIO settings".into());
        }
    }
    let mut bound = true;
    let mut access = accessible(&root.join("dev/vfio/vfio"));
    let mut ids = vec![];
    for p in [g, a] {
        let id = p.file_name().unwrap().to_str().ok_or("Invalid device identifier")?;
        if id.len() != 12
            || !id.bytes().enumerate().all(|(i, b)| match i {
                4 | 7 => b == b':',
                10 => b == b'.',
                11 => matches!(b, b'0'..=b'7'),
                _ => b.is_ascii_hexdigit() && !b.is_ascii_uppercase(),
            })
        {
            return Err("Invalid device identifier".into());
        }
        if !line(p.join("reset_method")).starts_with("flr") {
            return Err("Function reset unavailable".into());
        }
        let group = p.join("iommu_group").canonicalize()?;
        let number = group.file_name().ok_or("IOMMU group missing")?;
        if group.parent() != Some(root.join("sys/kernel/iommu_groups").canonicalize()?.as_path())
            || !number.as_bytes().iter().all(u8::is_ascii_digit)
        {
            return Err("IOMMU group missing".into());
        }
        let mut seen = false;
        for member in fs::read_dir(group.join("devices"))? {
            let name = member?.file_name();
            if ![g, a].iter().any(|v| v.file_name() == Some(&name)) {
                return Err("IOMMU group shared with host".into());
            }
            seen |= name == id;
        }
        if !seen {
            return Err("IOMMU membership changed".into());
        }
        let driver = p.join("driver");
        bound &= driver.exists() && driver.canonicalize()?.file_name() == Some("vfio-pci".as_ref());
        access &= accessible(&root.join("dev/vfio").join(number));
        ids.push(id.to_string());
    }
    if !bound {
        return Err("Arc A380 + audio isolated, awaiting VFIO".into());
    }
    if !access {
        return Err("No access to VFIO group".into());
    }
    Ok(ids)
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    #[test]
    fn isolated_pair() -> Result<()> {
        let root = std::env::temp_dir().join(format!("vm-arc-{}", std::process::id()));
        fs::create_dir(&root)?;
        let pci = root.join("sys/bus/pci/devices");
        let groups = root.join("sys/kernel/iommu_groups");
        let nodes = root.join("dev/vfio");
        let driver = root.join("drivers/vfio-pci");
        for dir in [&pci, &nodes, &driver, &root.join("drivers/nvidia")] {
            fs::create_dir_all(dir)?;
        }
        fs::write(nodes.join("vfio"), "0")?;
        let add = |slot: &str, id: &str, group: &str, class: &str| -> Result<std::path::PathBuf> {
            let card = root.join("switch").join(group).join(slot);
            let group_dir = groups.join(group);
            fs::create_dir_all(&card)?;
            fs::create_dir_all(group_dir.join("devices"))?;
            symlink(&card, pci.join(slot))?;
            symlink(&card, group_dir.join("devices").join(slot))?;
            symlink(&group_dir, card.join("iommu_group"))?;
            let display = id == "0x2c02";
            for (k, v) in [
                ("vendor", if display { "0x10de" } else { "0x8086" }),
                ("device", id),
                ("class", class),
                ("reset_method", "flr bus"),
                ("boot_vga", if display { "1" } else { "0" }),
                ("subsystem_vendor", "test"),
                ("subsystem_device", "test"),
            ] {
                fs::write(card.join(k), v)?;
            }
            fs::write(nodes.join(group), "0")?;
            Ok(card)
        };
        let display = add("0000:01:00.0", "0x2c02", "1", "0x030000")?;
        symlink(root.join("drivers/nvidia"), display.join("driver"))?;
        let g = add("0000:02:00.0", "0x56a5", "2", "0x030000")?;
        assert!(!Arc::inspect(&root).ready());
        let a = add("0000:03:00.0", "0x4f92", "3", "0x040300")?;
        symlink(&driver, g.join("driver"))?;
        assert!(!Arc::inspect(&root).ready());
        symlink(&driver, a.join("driver"))?;
        assert_eq!(devices(&root)?, ["0000:02:00.0", "0000:03:00.0"]);
        let shared = groups.join("3/devices/other");
        fs::write(&shared, "0")?;
        assert!(!Arc::inspect(&root).ready());
        fs::remove_file(shared)?;
        for (path, value) in [
            (a.join("reset_method"), "bus"),
            (g.join("boot_vga"), "1"),
            (a.join("subsystem_device"), "foreign"),
            (display.join("boot_vga"), "0"),
        ] {
            let old = line(&path);
            fs::write(&path, value)?;
            assert!(!Arc::inspect(&root).ready());
            fs::write(&path, old)?;
        }
        let flag = root.join("sys/module/vfio_iommu_type1/parameters/allow_unsafe_interrupts");
        fs::create_dir_all(flag.parent().unwrap())?;
        fs::write(&flag, "Y")?;
        assert!(!Arc::inspect(&root).ready());
        fs::remove_file(flag)?;
        assert!(Arc::inspect(&root).ready());
        fs::remove_file(nodes.join("2"))?;
        assert!(!Arc::inspect(&root).ready());
        fs::remove_dir_all(root)?;
        Ok(())
    }
}
