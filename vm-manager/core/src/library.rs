use crate::{
    Result,
    arc::Arc,
    line,
    session::{Context, atomic},
};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File},
    io::Read,
    os::unix::fs::FileTypeExt,
    path::Path,
    process::Command,
};

#[derive(Serialize, Deserialize)]
pub struct Machine {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub media: String,
    pub ram: u8,
    pub cpus: u8,
    pub arc: bool,
    pub net: bool,
    #[serde(skip_deserializing, skip_serializing_if = "str::is_empty")]
    pub state: &'static str,
    #[serde(skip_deserializing)]
    pub attached: bool,
}
const BUILTINS: [(&str, &str, &str); 2] = [
    ("primary", "Nautica OS", "d9bb4cf2-f90e-443a-9570-a5917b8cd624"),
    ("backup", "Nautica OS LTS", "a3220cab-33c9-4bd6-8c70-17586f48ea26"),
];
fn uuid(id: &str) -> bool {
    id.len() == 36
        && id.bytes().enumerate().all(|(i, b)| {
            if matches!(i, 8 | 13 | 18 | 23) { b == b'-' } else { b.is_ascii_hexdigit() && !b.is_ascii_uppercase() }
        })
}
fn regular(file: &Path) -> bool {
    file.symlink_metadata().is_ok_and(|m| m.is_file())
}
fn standalone(file: &Path) -> Result<()> {
    if !regular(file) {
        return Err("VM disk missing. Original file preserved.".into());
    }
    let mut h = [0u8; 104];
    File::open(file)?.read_exact(&mut h).map_err(|_| "Disk header is incomplete")?;
    if &h[..4] != b"QFI\xfb"
        || !matches!(u32::from_be_bytes(h[4..8].try_into()?), 2 | 3)
        || h[8..20] != [0; 12]
        || h[32..36] != [0; 4]
        || (h[7] == 3 && h[79] & 7 != 0)
    {
        return Err("Choose a clean, standalone QCOW2 disk".into());
    }
    Ok(())
}
fn xml(path: &Path) -> Result<String> {
    let s = path.to_str().ok_or("Invalid path")?;
    if s.chars().any(char::is_control) {
        return Err("Invalid path".into());
    }
    Ok(s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('\'', "&apos;")
        .replace('"', "&quot;"))
}
fn profile(file: &Path, id: &str, kind: &str) -> Option<Machine> {
    if !regular(file) {
        return None;
    }
    let p: Machine = serde_json::from_slice(&fs::read(file).ok()?).ok()?;
    (p.id == id && p.kind == kind && matches!(p.ram, 2 | 4 | 8) && matches!(p.cpus, 2 | 4 | 8)).then_some(p)
}
impl Context {
    pub fn machines(&self, note: &mut String) -> Result<Vec<Machine>> {
        let root = self.library.join("machines");
        let mut all = vec![];
        for (kind, name, id) in BUILTINS {
            let dir = root.join(id);
            fs::create_dir_all(&dir)?;
            if !dir.symlink_metadata()?.is_dir() {
                return Err("Review the VM directory".into());
            }
            let file = dir.join("profile.json");
            let mut row = Machine {
                id: id.into(),
                name: name.into(),
                kind: kind.into(),
                media: String::new(),
                ram: 4,
                cpus: 4,
                arc: false,
                net: false,
                state: "",
                attached: false,
            };
            if file.try_exists()? {
                if let Some(p) = profile(&file, id, kind) {
                    row.ram = p.ram;
                    row.cpus = p.cpus;
                    row.arc = p.arc
                } else {
                    *note = "Invalid trial settings. Using safe defaults.".into()
                }
            }
            all.push(row);
        }
        for e in fs::read_dir(root)? {
            let e = e?;
            let id = e.file_name().to_string_lossy().into_owned();
            if !e.file_type()?.is_dir() || BUILTINS.iter().any(|b| b.2 == id) {
                continue;
            }
            let file = e.path().join("profile.json");
            if !regular(&file) {
                continue;
            }
            if uuid(&id)
                && let Some(p) = profile(&file, &id, "disk")
            {
                all.push(p)
            } else {
                *note = "Skipped an unreadable VM profile. Disk preserved.".into()
            }
        }
        all[2..].sort_by(|a, b| a.name.cmp(&b.name).then(a.id.cmp(&b.id)));
        Ok(all)
    }
    fn image(&self, args: &[&str]) -> Result<()> {
        let rt = self.tools.join("runtime");
        let status = self
            .logged(rt.join("bin/ld-linux-x86-64.so.2"), "disk.log")?
            .args(["--inhibit-cache", "--library-path"])
            .arg(rt.join("lib"))
            .arg(rt.join("bin/qemu-img"))
            .args(args)
            .status()?;
        if !status.success() {
            return Err("Disk operation failed. See disk.log in the VM library.".into());
        }
        Ok(())
    }
    pub fn import(&self, path: &str) -> Result<String> {
        let src = fs::canonicalize(path)?;
        if !src.is_file() || src.metadata()?.len() == 0 {
            return Err("Select a regular disk image".into());
        }
        let ext = src.extension().unwrap_or_default().to_string_lossy().to_ascii_lowercase();
        match ext.as_str() {
            "qcow2" => standalone(&src)?,
            "iso" | "raw" | "img" => (),
            _ => return Err("Choose ISO, QCOW2, IMG or RAW".into()),
        }
        let id = line("/proc/sys/kernel/random/uuid");
        if !uuid(&id) {
            return Err("Cannot allocate VM directory".into());
        }
        let dir = self.library.join("machines").join(&id);
        let name = src.file_stem().unwrap_or_default().to_string_lossy().to_string();
        let source = src.to_str().ok_or("Invalid disk path")?;
        fs::create_dir(&dir)?;
        let result = (|| -> Result<()> {
            let target = dir.join("system.qcow2");
            let disk = target.to_str().ok_or("Invalid disk path")?;
            if ext == "iso" {
                self.image(&["create", "-f", "qcow2", disk, "48G"])?
            } else {
                self.image(&[
                    "convert",
                    "-f",
                    if ext == "qcow2" { "qcow2" } else { "raw" },
                    "-O",
                    "qcow2",
                    source,
                    disk,
                ])?
            }
            self.image(&["check", "-f", "qcow2", disk])?;
            Machine {
                id: id.clone(),
                name,
                kind: "disk".into(),
                media: if ext == "iso" { source.to_string() } else { String::new() },
                ram: 4,
                cpus: 4,
                arc: false,
                net: false,
                state: "",
                attached: false,
            }
            .save(self)
        })();
        if let Err(e) = result {
            let _ = fs::remove_dir_all(dir);
            return Err(e);
        }
        Ok(id)
    }
    fn verified(&self, name: &str) -> Result<String> {
        let path = self.images.join(name);
        if !regular(&path) {
            return Err(format!("Missing image {name}").into());
        }
        let record: serde_json::Value = serde_json::from_reader(File::open(self.images.join("inventory.json"))?)?;
        let result = Command::new("/usr/bin/sha256sum").stdin(File::open(&path)?).output()?;
        let text = std::str::from_utf8(&result.stdout)?;
        if !result.status.success() || text.len() < 64 || record["digests"][name] != &text[..64] {
            return Err("Image checksum mismatch. Boot stopped.".into());
        }
        xml(&path)
    }
}
impl Machine {
    pub fn save(&self, c: &Context) -> Result<()> {
        let mut fields = serde_json::to_value(self)?;
        fields.as_object_mut().unwrap().retain(|k, _| k != "state" && k != "attached");
        atomic(&c.library.join("machines").join(&self.id).join("profile.json"), &serde_json::to_vec(&fields)?)
    }
    pub fn change(&mut self, c: &Context, op: &str) -> Result<&'static str> {
        match op {
            "check" if self.kind == "disk" => {
                let disk = c.library.join("machines").join(&self.id).join("system.qcow2");
                standalone(&disk)?;
                c.image(&["check", "-f", "qcow2", disk.to_str().ok_or("Invalid disk path")?])?;
                return Ok("Disk check passed. No changes made.");
            }
            "check" => {
                self.config(c, None, false)?;
                return Ok("Kernel and boot archive verified.");
            }
            "arc" => self.arc = !self.arc,
            "net" if self.kind == "disk" => self.net = !self.net,
            "eject" if self.kind == "disk" => self.media.clear(),
            "cpus" | "ram" => {
                let n = if op == "cpus" { &mut self.cpus } else { &mut self.ram };
                *n = if *n == 8 { 2 } else { *n * 2 }
            }
            _ => return Err("Unknown operation for this VM".into()),
        }
        self.save(c)?;
        Ok("")
    }
    pub fn config(&self, c: &Context, arc: Option<&Arc>, graphical: bool) -> Result<String> {
        let folder = c.library.join("machines").join(&self.id);
        let fw = c.tools.join("runtime/firmware");
        let mut devices = String::new();
        let mut extra = String::new();
        let mut os;
        if self.kind == "disk" {
            let disk = folder.join("system.qcow2");
            standalone(&disk)?;
            let vars = folder.join("variables.fd");
            let template = fw.join("OVMF_VARS.4m.fd");
            if !vars.try_exists()? {
                let mut out = File::create_new(&vars)?;
                std::io::copy(&mut File::open(&template)?, &mut out)?;
                out.sync_all()?;
            }
            if !regular(&vars) || vars.metadata()?.len() != template.metadata()?.len() {
                return Err("Review damaged EFI variables before boot".into());
            }
            os = format!(
                "<loader readonly='yes' type='pflash'>{}</loader><nvram>{}</nvram>",
                xml(&fw.join("OVMF_CODE.4m.fd"))?,
                xml(&vars)?
            );
            devices = format!(
                "<disk type='file' device='disk'><driver name='qemu' type='qcow2'/><source file='{}'/><target dev='sda' bus='sata'/></disk>",
                xml(&disk)?
            );
            if !self.media.is_empty() {
                let media = Path::new(&self.media);
                if !media.is_file() {
                    return Err("Installer is missing. Eject it or restore the ISO.".into());
                }
                os += "<boot dev='cdrom'/>";
                devices += &format!(
                    "<disk type='file' device='cdrom'><driver name='qemu' type='raw'/><source file='{}'/><target dev='sdb' bus='sata'/><readonly/></disk>",
                    xml(media)?
                );
            }
            os += "<boot dev='hd'/>";
        } else {
            let (kernel, initrd) =
                if self.kind == "primary" { ("linux", "initrd") } else { ("linux-lts", "recovery-initrd") };
            os = format!(
                "<kernel>{}</kernel><initrd>{}</initrd><cmdline>console=ttyS0,115200 quiet nautica.mode=desktop</cmdline>",
                c.verified(kernel)?,
                c.verified(initrd)?
            )
        }
        if self.net {
            devices += "<interface type='user'><model type='virtio'/><rom enabled='no'/></interface>"
        }
        if let Some(gpu) = arc.filter(|gpu| self.arc && gpu.ready()) {
            for s in &gpu.devices {
                devices += &format!(
                    "<hostdev mode='subsystem' type='pci' managed='no'><source><address domain='0x{}' bus='0x{}' slot='0x{}' function='0x{}'/></source></hostdev>",
                    &s[..4],
                    &s[5..7],
                    &s[8..10],
                    &s[11..]
                );
            }
        }
        if graphical {
            let path = c
                .display
                .as_ref()
                .filter(|p| p.metadata().is_ok_and(|m| m.file_type().is_socket()))
                .ok_or("No Wayland display available. Use headless to boot without a window.")?;
            extra = format!(
                "<qemu:commandline><qemu:arg value='-display'/><qemu:arg value='gtk,gl=off,zoom-to-fit=on,clipboard=off'/><qemu:env name='WAYLAND_DISPLAY' value='{}'/><qemu:env name='GDK_BACKEND' value='wayland'/></qemu:commandline>",
                xml(path)?
            );
        }
        Ok(format!(
            concat!(
                "<domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'><name>nautica-{}</name><uuid>{}</uuid>",
                "<memory unit='GiB'>{}</memory><vcpu>{}</vcpu><os><type arch='x86_64' machine='q35'>hvm</type>{}</os><features><acpi/><apic/></features>",
                "<cpu mode='host-passthrough'/><devices><emulator>{}</emulator><input type='keyboard' bus='usb'/><input type='tablet' bus='usb'/>",
                "<video><model type='vga'/></video>{}</devices>{}</domain>"
            ),
            &self.id[..8],
            self.id,
            self.ram,
            self.cpus,
            os,
            xml(&c.tools.join("qemu-system-x86_64"))?,
            devices,
            extra
        ))
    }
}
