use nautica_network::{Lab, Manager, Result};
use std::{
    env, fs,
    os::unix::{fs::MetadataExt, net::UnixListener},
    path::Path,
    process::ExitCode,
};

fn run() -> Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    let usage = "Highly Experimental · No host control\nUsage: nautica-networkd --observe|--lab /private/dir/socket";
    let [mode, path] = args.as_slice() else {
        return Err(usage.into());
    };
    if !matches!(mode.as_str(), "--observe" | "--lab") {
        return Err(usage.into());
    }
    let path = Path::new(path);
    let parent = path.parent().filter(|p| p.is_absolute()).ok_or(usage)?;
    let dir = fs::symlink_metadata(parent).map_err(|e| e.to_string())?;
    if !dir.is_dir() || dir.mode() & 0o077 != 0 || dir.uid() != unsafe { libc::geteuid() } {
        return Err("Choose a private directory you own (0700)".into());
    }
    unsafe {
        libc::umask(0o077);
    }
    let lab = if mode == "--lab" {
        Some(Lab::new()?)
    } else {
        None
    };
    let mut manager = Manager::new(lab)?;
    let listener =
        UnixListener::bind(path).map_err(|e| format!("Cannot claim service socket: {e}"))?;
    for stream in listener.incoming() {
        let stream = stream.map_err(|e| e.to_string())?;
        let _ = nautica_network::serve(stream, &mut manager);
    }
    Ok(())
}
fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
