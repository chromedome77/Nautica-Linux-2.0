use crate::{Result, virt::Session};
use std::{
    env,
    ffi::CString,
    fs::{self, File, OpenOptions},
    os::unix::{
        fs::{FileTypeExt, MetadataExt, OpenOptionsExt},
        process::CommandExt,
    },
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::Duration,
};
pub struct Context {
    pub tools: PathBuf,
    pub library: PathBuf,
    pub images: PathBuf,
    pub display: Option<PathBuf>,
    run: PathBuf,
    _lock: File,
}
fn owned(p: &Path) -> bool {
    p.symlink_metadata().is_ok_and(|m| m.is_dir() && m.uid() == unsafe { libc::geteuid() } && m.mode() & 0o077 == 0)
}
fn seat(root: &Path) -> Result<(PathBuf, Option<PathBuf>)> {
    let mut candidates = vec![];
    for e in fs::read_dir(root)? {
        let p = e?.path();
        if !p.file_name().unwrap().as_encoded_bytes().starts_with(b"pacific-seat-") || !owned(&p) {
            continue;
        }
        for child in fs::read_dir(&p)? {
            let item = child?;
            let name = item.file_name();
            if name.to_str().and_then(|s| s.strip_prefix("wayland-")).is_some_and(|n| n.parse::<u32>().is_ok())
                && item.file_type()?.is_socket()
                && item.metadata()?.uid() == unsafe { libc::geteuid() }
            {
                candidates.push((p.clone(), Some(item.path())));
            }
        }
    }
    match candidates.len() {
        1 => Ok(candidates.pop().unwrap()),
        0 => Err("No active Nautica session. Set XDG_RUNTIME_DIR to the VM session directory.".into()),
        _ => Err("Multiple Nautica displays. Set XDG_RUNTIME_DIR and WAYLAND_DISPLAY explicitly.".into()),
    }
}
pub fn atomic(path: &Path, data: &[u8]) -> Result<()> {
    use std::io::Write;
    let tmp = path.with_extension(format!("new-{}", std::process::id()));
    let mut f = File::create_new(&tmp)?;
    let result = f.write_all(data).and_then(|_| f.sync_all()).and_then(|_| fs::rename(&tmp, path));
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    Ok(result?)
}
impl Context {
    pub fn new() -> Result<Self> {
        // Foundation waits for the child control socket to close. Never let the daemon inherit it.
        if unsafe { libc::close_range(3, u32::MAX, libc::CLOSE_RANGE_CLOEXEC as i32) } != 0 {
            return Err(std::io::Error::last_os_error().into());
        }
        let uid = unsafe { libc::geteuid() };
        if uid == 0 {
            return Err("Run as a desktop user".into());
        }
        let tools = env::current_exe()?.parent().unwrap().to_owned();
        let home = PathBuf::from(env::var("HOME")?);
        if !home.is_absolute() {
            return Err("Missing home folder".into());
        }
        let (runtime, display) = match env::var_os("XDG_RUNTIME_DIR").filter(|v| !v.is_empty()) {
            Some(r) => {
                let root = PathBuf::from(r);
                let display = env::var_os("WAYLAND_DISPLAY").filter(|v| !v.is_empty()).map(|v| root.join(v));
                (root, display)
            }
            None => {
                let user = unsafe { libc::getpwuid(uid) };
                if user.is_null()
                    || env::var_os("PACIFIC_TEST").is_some()
                    || home.as_os_str().as_encoded_bytes()
                        != unsafe { std::ffi::CStr::from_ptr((*user).pw_dir) }.to_bytes()
                {
                    return Err("Missing desktop session".into());
                }
                seat(Path::new(&format!("/run/user/{uid}")))?
            }
        };
        if !runtime.is_absolute() || !owned(&runtime) {
            return Err("Choose a private desktop session directory".into());
        }
        let library = home.join(".local/share/nautica-vm");
        let run = runtime.join("nautica-vm");
        let images = home.join("Projects/NauticaOS/Previews/Hardware-7.3.11-nautica");
        for p in [
            &library,
            &run,
            &library.join("machines"),
            &library.join("config"),
            &library.join("config/libvirt"),
            &library.join("cache"),
            &library.join("data"),
        ] {
            fs::create_dir_all(p)?;
            if !owned(p) {
                return Err("VM library must be private".into());
            }
        }
        let lock = OpenOptions::new()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .custom_flags(libc::O_NOFOLLOW)
            .open(run.join("lock"))?;
        for i in 0.. {
            match lock.try_lock() {
                Ok(()) => break,
                Err(fs::TryLockError::WouldBlock) if i < 40 => thread::sleep(Duration::from_millis(50)),
                Err(fs::TryLockError::WouldBlock) => {
                    return Err("Another VM operation is in progress. Try again shortly.".into());
                }
                Err(fs::TryLockError::Error(e)) => return Err(e.into()),
            }
        }
        // Set libvirt's process-local paths before its first call or any worker threads.
        unsafe {
            for (key, sub) in [("XDG_CONFIG_HOME", "config"), ("XDG_DATA_HOME", "data"), ("XDG_CACHE_HOME", "cache")]
            {
                env::set_var(key, library.join(sub));
            }
            env::set_var("XDG_RUNTIME_DIR", &run);
            env::set_var("LIBVIRT_AUTOSTART", "0");
            env::remove_var("LD_PRELOAD");
            env::remove_var("LD_LIBRARY_PATH");
        }
        Ok(Self { tools, library, images, run, display, _lock: lock })
    }
    pub fn logged(&self, program: impl AsRef<Path>, name: &str) -> Result<Command> {
        let log = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .custom_flags(libc::O_NOFOLLOW)
            .open(self.library.join(name))?;
        let mut c = Command::new(program.as_ref());
        c.stdin(Stdio::null()).stdout(log.try_clone()?).stderr(log);
        Ok(c)
    }
    pub fn connect(&self) -> Result<(Session, String)> {
        let socket = self.run.join("libvirt/virtqemud-sock");
        let path = socket.to_str().ok_or("Invalid session path")?;
        if path.len() >= 106 || path.contains(['&', '?', '#', '%']) {
            return Err("Unsupported session path".into());
        }
        let uri = CString::new(format!("qemu+unix:///session?socket={path}"))?;
        if let Ok(conn) = Session::open(&uri) {
            return Ok((conn, String::new()));
        }
        atomic(&self.library.join("config/libvirt/qemu.conf"), b"stdio_handler=\"file\"\nmax_core=0\n")?;
        let mut cmd = self.logged("/usr/bin/bwrap", "session.log")?;
        cmd.current_dir(&self.tools)
            .args(["--bind", "/", "/", "--dev-bind", "/dev", "/dev", "--overlay-src", "/usr", "--overlay-src"])
            .arg(self.tools.join("usr"))
            .args([
                "--ro-overlay",
                "/usr",
                "--setenv",
                "PATH",
                "/usr/bin",
                "--setenv",
                "LD_LIBRARY_PATH",
                "/usr/lib",
                "/usr/bin/virtqemud",
                "-t",
                "45",
            ]);
        unsafe {
            cmd.pre_exec(|| {
                if libc::setsid() < 0 {
                    return Err(std::io::Error::last_os_error());
                }
                libc::alarm(0);
                Ok(())
            });
        }
        let mut child = cmd.spawn()?;
        for _ in 0..80 {
            thread::sleep(Duration::from_millis(75));
            if let Ok(conn) = Session::open(&uri) {
                return Ok((conn, "Local session connected".into()));
            }
            if child.try_wait()?.is_some() {
                break;
            }
        }
        Err("Cannot open the local libvirt session. See session.log in the VM library.".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::{fs::DirBuilderExt, net::UnixListener};
    #[test]
    fn choose_only_one() {
        let root = env::temp_dir().join(format!("vm-seat-{}", std::process::id()));
        fs::create_dir(&root).unwrap();
        let mut sockets = vec![];
        assert!(seat(&root).is_err());
        for i in 1..=2 {
            let p = root.join(format!("pacific-seat-{i}"));
            fs::DirBuilder::new().mode(0o700).create(&p).unwrap();
            sockets.push(UnixListener::bind(p.join("wayland-0")).unwrap());
            if i == 1 { assert_eq!(seat(&root).unwrap().0, p) } else { assert!(seat(&root).is_err()) }
        }
        fs::remove_dir_all(root).unwrap();
    }
}
