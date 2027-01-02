#[path = "nautica-networkd/events.rs"]
mod events;
use nautica_network::{Lab, Manager, Result};
use std::{
    env, fs,
    os::fd::AsRawFd,
    os::unix::{fs::MetadataExt, net::UnixListener},
    path::Path,
    process::ExitCode,
};

fn run() -> Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    let usage = "Highly Experimental · No host control\nUsage: nautica-networkd --observe SOCKET | --lab SOCKET [--profiles PRIVATE_DIRECTORY]";
    let (mode, path, profiles) = match args.as_slice() {
        [mode, path] if matches!(mode.as_str(), "--lab" | "--observe") => (mode, path, None),
        [mode, path, flag, dir] if mode == "--lab" && flag == "--profiles" => {
            (mode, path, Some(Path::new(dir)))
        }
        _ => return Err(usage.into()),
    };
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
        Some(Lab::open(profiles)?)
    } else {
        None
    };
    let events = lab
        .as_ref()
        .map(|_| events::subscribe())
        .transpose()
        .map_err(|e| format!("Cannot watch lab links: {e}"))?;
    let mut manager = Manager::new(lab)?;
    let listener =
        UnixListener::bind(path).map_err(|e| format!("Cannot claim service socket: {e}"))?;
    loop {
        let timeout = manager.timer()?;
        let watch = |fd| libc::pollfd {
            fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let mut fds = [
            watch(listener.as_raw_fd()),
            watch(events.as_ref().map_or(-1, AsRawFd::as_raw_fd)),
        ];
        let n = unsafe { libc::poll(fds.as_mut_ptr(), 2, timeout) };
        if n == 0 {
            continue;
        }
        if n < 0 {
            let e = std::io::Error::last_os_error();
            if e.kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            return Err(e.to_string());
        }
        if fds[1].revents != 0
            && let Some(socket) = &events
        {
            events::drain(socket).map_err(|e| e.to_string())?;
            manager.link_event()?;
        }
        if fds[0].revents == 0 {
            continue;
        }
        let (stream, _) = listener.accept().map_err(|e| e.to_string())?;
        let _ = nautica_network::serve(stream, &mut manager);
    }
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
