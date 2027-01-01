use std::{env, os::unix::process::CommandExt, process::Command};
fn main() -> std::io::Result<()> {
    let r = env::current_exe()?.with_file_name("runtime");
    Err(Command::new(r.join("bin/ld-linux-x86-64.so.2"))
        .env("QEMU_MODULE_DIR", r.join("modules"))
        .env("GSETTINGS_SCHEMA_DIR", &r)
        .args(["--inhibit-cache", "--library-path"])
        .arg(r.join("lib"))
        .arg(r.join("bin/qemu-system-x86_64"))
        .arg("-L")
        .arg(r.join("firmware"))
        .args(env::args_os().skip(1))
        .exec())
}
