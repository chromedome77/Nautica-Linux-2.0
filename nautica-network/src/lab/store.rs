use super::{Profile, profile};
use crate::Result;
use std::{
    collections::BTreeMap,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    os::{
        fd::AsRawFd,
        unix::fs::{MetadataExt, OpenOptionsExt},
    },
    path::{Path, PathBuf},
};

type Profiles = BTreeMap<String, Profile>;
pub(super) const LIMIT: usize = 128;

fn encode(profiles: &Profiles) -> String {
    let mut data = format!("NauticaNetwork\t1\t{}\n", profiles.len());
    for (name, p) in profiles {
        data += &p.fields(name);
        data.push('\n');
    }
    data
}

fn decode(data: &str) -> Result<Profiles> {
    let mut profiles = Profiles::new();
    for line in data.lines().skip(1) {
        let args: Vec<_> = line.split('\t').collect();
        let (name, p) = profile(&args)?;
        if profiles.len() >= LIMIT || profiles.insert(name.to_owned(), p).is_some() {
            return Err("Duplicate or excessive saved profiles".into());
        }
    }
    if encode(&profiles) != data {
        return Err("Unrecognized or incomplete profile file".into());
    }
    Ok(profiles)
}

pub(super) struct Store {
    dir: File,
    original: Option<String>,
}
impl Store {
    pub(super) fn open(path: &Path) -> Result<(Self, Profiles)> {
        if !path.is_absolute() {
            return Err("Use an absolute profile directory".into());
        }
        let dir = File::options()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_DIRECTORY)
            .open(path)
            .map_err(|e| e.to_string())?;
        let meta = dir.metadata().map_err(|e| e.to_string())?;
        if meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o777 != 0o700 {
            return Err("Use a private profile directory you own (0700)".into());
        }
        dir.try_lock()
            .map_err(|_| "Profile directory already locked or unavailable")?;
        let mut store = Self {
            dir,
            original: None,
        };
        store.original = store
            .read()
            .map_err(|e| format!("Cannot read profiles: {e}"))?;
        let profiles = store
            .original
            .as_deref()
            .map(decode)
            .transpose()?
            .unwrap_or_default();
        Ok((store, profiles))
    }
    fn path(&self, name: &str) -> PathBuf {
        // Keep all operations relative to the same locked directory even if it moves.
        Path::new("/proc/self/fd")
            .join(self.dir.as_raw_fd().to_string())
            .join(name)
    }
    fn read(&self) -> io::Result<Option<String>> {
        let file = match File::options()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
            .open(self.path("profiles"))
        {
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            result => result?,
        };
        let meta = file.metadata()?;
        if !meta.is_file()
            || meta.uid() != unsafe { libc::geteuid() }
            || meta.nlink() != 1
            || meta.mode() & 0o777 != 0o600
        {
            return Err(io::Error::other(
                "Expected a private, single-link profile file (0600)",
            ));
        }
        let mut text = String::new();
        file.take(65537).read_to_string(&mut text)?;
        if text.len() > 65536 {
            return Err(io::Error::other("Profile file exceeds 64 KiB"));
        }
        Ok(Some(text))
    }
    pub(super) fn save(&mut self, profiles: &Profiles) -> io::Result<Option<io::Error>> {
        if self.read()? != self.original {
            return Err(io::Error::other(
                "Profiles changed on disk. Restart the lab before editing.",
            ));
        }
        let data = encode(profiles);
        let tmp = self.path(&format!(".profiles-{}", std::process::id()));
        let mut file = OpenOptions::new()
            .write(true)
            .mode(0o600)
            .create_new(true)
            .open(&tmp)?;
        if let Err(e) = file
            .write_all(data.as_bytes())
            .and_then(|_| file.sync_all())
            .and_then(|_| fs::rename(&tmp, self.path("profiles")))
        {
            let _ = fs::remove_file(tmp);
            return Err(e);
        }
        self.original = Some(data);
        // Once renamed, callers must keep memory consistent even if the durability barrier fails.
        Ok(self.dir.sync_all().err())
    }
}
