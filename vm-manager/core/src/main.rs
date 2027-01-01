// SPDX-License-Identifier: GPL-2.0-or-later
mod arc;
mod library;
mod session;
mod virt;
use serde_json::{Value, json};
use session::Context;
use std::{env, ffi::CString, fs, os::unix::ffi::OsStrExt, path::Path, process::ExitCode};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn line(path: impl AsRef<Path>) -> String {
    fs::read_to_string(path).unwrap_or_default().lines().next().unwrap_or_default().to_string()
}
fn accessible(path: &Path) -> bool {
    CString::new(path.as_os_str().as_bytes())
        .is_ok_and(|p| unsafe { libc::access(p.as_ptr(), libc::R_OK | libc::W_OK) == 0 })
}
fn perform(op: &str, arg: &str) -> Result<Value> {
    if !matches!(
        op,
        "list"
            | "status"
            | "start"
            | "headless"
            | "pause"
            | "resume"
            | "shutdown"
            | "check"
            | "ram"
            | "cpus"
            | "net"
            | "arc"
            | "eject"
            | "import"
    ) {
        return Err("Unknown command. Run nautica-vm --help.".into());
    }
    if !matches!(op, "list" | "status") && arg.is_empty() {
        return Err("Specify a VM or an import path.".into());
    }
    let c = Context::new()?;
    let (conn, mut note) = c.connect()?;
    let kvm = accessible(Path::new("/dev/kvm"));
    let gpu = arc::Arc::inspect(Path::new("/"));
    let mut key = arg.to_string();
    if op == "import" {
        key = c.import(arg)?;
        note = "Private disk ready. Original unchanged.".into();
    }
    let mut rows = c.machines(&mut note)?;
    if !key.is_empty() {
        let target = rows.iter().find(|m| m.id == key || m.kind != "disk" && m.kind == key);
        if let Some(m) = target {
            key = m.id.clone()
        } else if op != "list" {
            return Err("Unknown VM. Use primary, backup or the full UUID from list.".into());
        }
    }
    if op == "status" && !key.is_empty() {
        rows.retain(|p| p.id == key);
    }
    for p in &mut rows {
        let mut vm = conn.find(&p.id)?;
        if p.id == key && !matches!(op, "list" | "status" | "import") {
            if matches!(op, "pause" | "resume" | "shutdown") {
                vm.as_ref().ok_or("Guest already stopped")?.power(op)?;
                if op == "shutdown" {
                    note = "Shutdown requested. Waiting for the guest.".into()
                }
            } else {
                if vm.is_some() {
                    return Err("Stop this guest before changing it".into());
                }
                if matches!(op, "start" | "headless") {
                    if !kvm {
                        return Err("KVM access unavailable".into());
                    }
                    let graphical = op == "start";
                    let config = p.config(&c, Some(&gpu), graphical)?;
                    if p.arc && !gpu.ready() {
                        note = format!("Using virtual graphics. {}", gpu.status)
                    }
                    vm = Some(match conn.start(&config) {
                        Ok(vm) => vm,
                        Err(_) if p.arc && gpu.ready() => match conn.find(&p.id)? {
                            Some(vm) => vm,
                            None => {
                                note = "Arc unavailable. Retried with virtual graphics.".into();
                                conn.start(&p.config(&c, None, graphical)?)?
                            }
                        },
                        Err(e) => return Err(e),
                    });
                } else {
                    note = p.change(&c, op)?.into()
                }
            }
        }
        if let Some(vm) = vm {
            p.state = vm.state()?;
            p.attached = vm.attached()?
        } else {
            p.state = "Off"
        }
    }
    Ok(
        json!({"machines":rows,"session":conn.version()?,"qemu":line(c.tools.join("qemu.version")),"kvm":kvm,"gpu":gpu.status,"ready":gpu.ready(),"selected":key,"note":note}),
    )
}
fn clean(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).collect()
}
fn show(report: &Value) {
    for row in report["machines"].as_array().unwrap() {
        let text = |key: &str| row[key].as_str().unwrap();
        let id = if text("kind") == "disk" { text("id") } else { text("kind") };
        println!("{id:<36} {:<11} {} vCPU  {} GiB  {}", text("state"), row["cpus"], row["ram"], clean(text("name")));
    }
    if let Some(note) = report["note"].as_str().filter(|s| !s.is_empty()) {
        println!("{}", clean(note));
    }
}
fn main() -> ExitCode {
    let mut args = env::args();
    let helper = Path::new(&args.next().unwrap()).file_name() == Some("machines".as_ref());
    let mut args = args.peekable();
    let json = if args.peek().is_some_and(|s| s == "--json") {
        args.next();
        true
    } else {
        helper
    };
    let command = args.next().unwrap_or_else(|| "list".into());
    if matches!(command.as_str(), "-h" | "--help" | "help") {
        println!(
            "nautica-vm [--json] list | status [VM] | import PATH\nnautica-vm [--json] start|headless|pause|resume|shutdown|check VM\nnautica-vm [--json] cpus|ram|net|arc|eject VM\nVM is primary, backup or the complete UUID of an imported disk.\nStart opens a display. Headless runs without a window. Shutdown requests ACPI power off.\nCPU and RAM cycle through 2, 4 and 8. Network and Arc toggle. Only change stopped guests."
        );
        return ExitCode::SUCCESS;
    }
    let arg = args.next().unwrap_or_default();
    unsafe {
        libc::umask(0o077);
        libc::alarm(if command == "import" { 3600 } else { 40 });
    }
    let result = if args.next().is_some() || (!helper && command == "list" && !arg.is_empty()) {
        Err("Unexpected argument. Use nautica-vm --help.".into())
    } else {
        perform(&command, &arg)
    };
    match result {
        Ok(report) => {
            if json {
                println!("{report}")
            } else {
                show(&report)
            }
            ExitCode::SUCCESS
        }
        Err(e) => {
            if json {
                println!("{}", json!({"error":e.to_string()}))
            } else {
                eprintln!("nautica-vm: {}", clean(&e.to_string()))
            }
            ExitCode::FAILURE
        }
    }
}
