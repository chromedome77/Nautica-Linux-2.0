use libc::{S_IFDIR, S_IFREG};
use std::{
    collections::HashSet,
    env,
    ffi::{CStr, CString, c_char, c_void},
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    os::unix::{
        ffi::OsStrExt,
        fs::{MetadataExt, OpenOptionsExt},
    },
    path::{Path, PathBuf},
    ptr,
};
pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
type Handle = *mut c_void;
#[link(name = "archive")]
unsafe extern "C" {
    fn archive_read_new() -> Handle;
    fn archive_read_free(a: Handle) -> i32;
    fn archive_read_support_format_all(a: Handle) -> i32;
    fn archive_read_support_filter_none(a: Handle) -> i32;
    fn archive_read_support_filter_gzip(a: Handle) -> i32;
    fn archive_read_support_filter_bzip2(a: Handle) -> i32;
    fn archive_read_support_filter_xz(a: Handle) -> i32;
    fn archive_read_support_filter_zstd(a: Handle) -> i32;
    fn archive_read_support_filter_rpm(a: Handle) -> i32;
    fn archive_read_open_fd(a: Handle, fd: i32, block: usize) -> i32;
    fn archive_read_next_header(a: Handle, e: *mut Handle) -> i32;
    fn archive_read_data(a: Handle, b: *mut u8, n: usize) -> isize;
    fn archive_read_close(a: Handle) -> i32;
    fn archive_format(a: Handle) -> i32;
    fn archive_entry_pathname_utf8(e: Handle) -> *const c_char;
    fn archive_entry_filetype(e: Handle) -> u32;
    fn archive_entry_symlink(e: Handle) -> *const c_char;
    fn archive_entry_hardlink(e: Handle) -> *const c_char;
    fn archive_entry_is_encrypted(e: Handle) -> i32;
    fn archive_entry_size(e: Handle) -> i64;
    fn archive_entry_new() -> Handle;
    fn archive_entry_free(e: Handle);
    fn archive_entry_set_pathname(e: Handle, s: *const c_char);
    fn archive_entry_set_filetype(e: Handle, t: u32);
    fn archive_entry_set_perm(e: Handle, p: u32);
    fn archive_entry_set_size(e: Handle, n: i64);
    fn archive_entry_set_mtime(e: Handle, t: i64, n: i64);
    fn archive_write_new() -> Handle;
    fn archive_write_free(a: Handle) -> i32;
    fn archive_write_set_format_zip(a: Handle) -> i32;
    fn archive_write_set_format_7zip(a: Handle) -> i32;
    fn archive_write_set_format_pax_restricted(a: Handle) -> i32;
    fn archive_write_add_filter_gzip(a: Handle) -> i32;
    fn archive_write_add_filter_xz(a: Handle) -> i32;
    fn archive_write_add_filter_zstd(a: Handle) -> i32;
    fn archive_write_open_fd(a: Handle, fd: i32) -> i32;
    fn archive_write_header(a: Handle, e: Handle) -> i32;
    fn archive_write_data(a: Handle, b: *const u8, n: usize) -> isize;
    fn archive_write_finish_entry(a: Handle) -> i32;
    fn archive_write_close(a: Handle) -> i32;
}
use std::os::fd::AsRawFd;
pub fn run(action: fn(Vec<String>) -> Result<()>) {
    unsafe {
        libc::umask(0o077);
        libc::setlocale(libc::LC_ALL, c"C.UTF-8".as_ptr());
    }
    if let Err(e) = action(env::args().skip(1).collect()) {
        println!("{e}");
        std::process::exit(1)
    }
}
pub fn check(ok: bool, why: &'static str) -> Result<()> {
    if ok { Ok(()) } else { Err(why.into()) }
}
pub fn clean(s: &str) -> Result<String> {
    check(
        !s.starts_with('/') && s.len() < 4096 && !s.contains('\\') && !s.bytes().any(|c| c < 32 || c == 127),
        "Unsafe archive path.",
    )?;
    let mut path = vec![];
    for p in s.split('/').filter(|p| !matches!(*p, "" | ".")) {
        check(p != ".." && p.len() <= 255, "Unsafe archive component.")?;
        path.push(p);
    }
    Ok(path.join("/"))
}
pub struct Temp(pub PathBuf);
impl Temp {
    pub fn new(parent: &Path) -> Result<Self> {
        let id = fs::read_to_string("/proc/sys/kernel/random/uuid")?;
        let dir = parent.join(format!(".pacific-{}", id.trim()));
        fs::create_dir(&dir)?;
        Ok(Self(dir))
    }
}
impl Drop for Temp {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
pub fn publish(src: &Path, out: &Path) -> Result<()> {
    let a = CString::new(src.as_os_str().as_bytes())?;
    let b = CString::new(out.as_os_str().as_bytes())?;
    check(
        unsafe { libc::renameat2(libc::AT_FDCWD, a.as_ptr(), libc::AT_FDCWD, b.as_ptr(), libc::RENAME_NOREPLACE) }
            == 0,
        "Choose a new name on a writable disk. Existing items are never replaced.",
    )
}
pub fn regular(p: &Path) -> Result<File> {
    check(p.symlink_metadata()?.is_file(), "Choose a regular file.")?;
    let f = OpenOptions::new().read(true).custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK).open(p)?;
    check(f.metadata()?.is_file(), "Source changed.")?;
    Ok(f)
}
#[derive(Default)]
struct Limits {
    seen: HashSet<String>,
    total: u64,
}
impl Limits {
    fn add(&mut self, path: &str, n: u64, limit: u64) -> Result<()> {
        check(!path.is_empty() && self.seen.insert(path.into()), "Empty or duplicate archive path.")?;
        check(self.seen.len() <= 50000 && n <= limit - self.total, "Archive exceeds the entry or byte limit.")?;
        self.total += n;
        Ok(())
    }
}
pub struct Item<'a> {
    pub path: String,
    pub directory: bool,
    pub bytes: u64,
    reader: &'a Reader,
}
impl Item<'_> {
    pub fn read(&self, mut out: impl Write) -> Result<()> {
        let mut left = self.bytes;
        let mut buf = [0u8; 65536];
        loop {
            let n = unsafe { archive_read_data(self.reader.0, buf.as_mut_ptr(), buf.len()) };
            if n == 0 {
                break;
            }
            check(n > 0 && n as u64 <= left, "Corrupt file data.")?;
            out.write_all(&buf[..n as usize])?;
            left -= n as u64;
        }
        check(left == 0, "An entry is incomplete.")
    }
    pub fn copy(&self, target: &Path) -> Result<()> {
        if self.directory {
            return Ok(fs::create_dir_all(target)?);
        }
        fs::create_dir_all(target.parent().ok_or("Missing folder")?)?;
        let mut file = File::create_new(target)?;
        self.read(&mut file)?;
        Ok(file.sync_data()?)
    }
}
struct Reader(Handle);
impl Drop for Reader {
    fn drop(&mut self) {
        unsafe {
            archive_read_free(self.0);
        }
    }
}
pub fn visit(p: &Path, limit: u64, mut f: impl FnMut(Item<'_>) -> Result<()>) -> Result<i32> {
    let file = regular(p)?;
    let reader = Reader(unsafe { archive_read_new() });
    let a = reader.0;
    check(!a.is_null(), "Archive reader unavailable.")?;
    unsafe {
        archive_read_support_format_all(a);
        archive_read_support_filter_none(a);
        archive_read_support_filter_gzip(a);
        archive_read_support_filter_bzip2(a);
        archive_read_support_filter_xz(a);
        archive_read_support_filter_zstd(a);
        archive_read_support_filter_rpm(a);
        check(archive_read_open_fd(a, file.as_raw_fd(), 65536) == 0, "Unsupported or damaged archive.")?;
    }
    let mut counts = Limits::default();
    loop {
        let mut e = ptr::null_mut();
        let status = unsafe { archive_read_next_header(a, &mut e) };
        if status == 1 {
            break;
        }
        check(status == 0 && !e.is_null(), "Damaged archive.")?;
        let (path, directory, bytes) = unsafe {
            let name = archive_entry_pathname_utf8(e);
            check(!name.is_null(), "Unreadable file name.")?;
            let kind = archive_entry_filetype(e);
            check(
                matches!(kind, S_IFREG | S_IFDIR)
                    && archive_entry_symlink(e).is_null()
                    && archive_entry_hardlink(e).is_null()
                    && archive_entry_is_encrypted(e) == 0,
                "Links, encrypted entries and special files are unsupported.",
            )?;
            (clean(CStr::from_ptr(name).to_str()?)?, kind == S_IFDIR, archive_entry_size(e) as u64)
        };
        if path.is_empty() && directory {
            continue;
        }
        counts.add(&path, bytes, limit)?;
        f(Item { path, directory, bytes, reader: &reader })?;
    }
    let format = unsafe { archive_format(a) } & 0xff0000;
    check(unsafe { archive_read_close(a) } == 0, "Incomplete archive.")?;
    Ok(format)
}
struct Entry(Handle);
impl Drop for Entry {
    fn drop(&mut self) {
        unsafe { archive_entry_free(self.0) }
    }
}
pub struct Writer {
    a: Handle,
    file: File,
    counts: Limits,
}
impl Drop for Writer {
    fn drop(&mut self) {
        unsafe {
            archive_write_free(self.a);
        }
    }
}
impl Writer {
    pub fn new(path: &Path, name: &str) -> Result<Self> {
        let file = File::create_new(path)?;
        let a = unsafe { archive_write_new() };
        check(!a.is_null(), "Archive writer unavailable.")?;
        let w = Self { a, file, counts: Limits::default() };
        unsafe {
            let format = if name.ends_with(".zip") {
                archive_write_set_format_zip(a)
            } else if name.ends_with(".7z") {
                archive_write_set_format_7zip(a)
            } else {
                let format = archive_write_set_format_pax_restricted(a);
                let filter = if name.ends_with(".tar.gz") {
                    archive_write_add_filter_gzip(a)
                } else if name.ends_with(".tar.xz") {
                    archive_write_add_filter_xz(a)
                } else if name.ends_with(".tar.zst") || name.ends_with(".ppm") {
                    archive_write_add_filter_zstd(a)
                } else if name.ends_with(".tar") {
                    0
                } else {
                    -1
                };
                check(filter == 0, "Use .zip, .7z, .tar, .tar.gz, .tar.xz or .tar.zst.")?;
                format
            };
            check(format == 0 && archive_write_open_fd(a, w.file.as_raw_fd()) == 0, "Cannot create archive.")?;
        }
        Ok(w)
    }
    pub fn add(&mut self, src: &Path, rel: &str) -> Result<bool> {
        let path = clean(rel)?;
        let st = src.symlink_metadata()?;
        check(st.is_file() || st.is_dir(), "Link or special file.")?;
        let dir = st.is_dir();
        let mut left = if dir { 0 } else { st.len() };
        self.counts.add(&path, left, 4 << 30)?;
        let name = CString::new(path)?;
        let entry = Entry(unsafe { archive_entry_new() });
        let e = entry.0;
        check(!e.is_null(), "Cannot allocate archive entry.")?;
        unsafe {
            archive_entry_set_pathname(e, name.as_ptr());
            archive_entry_set_filetype(e, if dir { S_IFDIR } else { S_IFREG });
            archive_entry_set_perm(e, if dir || st.mode() & 0o111 != 0 { 0o755 } else { 0o644 });
            archive_entry_set_size(e, left as i64);
            archive_entry_set_mtime(e, st.mtime(), 0);
            check(archive_write_header(self.a, e) == 0, "Cannot write archive header.")?;
        }
        if !dir {
            let mut input = regular(src)?;
            let now = input.metadata()?;
            check((now.dev(), now.ino(), now.len()) == (st.dev(), st.ino(), left), "Source changed.")?;
            let mut buf = [0u8; 65536];
            while left > 0 {
                let n = input.read(&mut buf[..left.min(65536) as usize])?;
                check(
                    n > 0 && unsafe { archive_write_data(self.a, buf.as_ptr(), n) } == n as isize,
                    "Could not copy source data.",
                )?;
                left -= n as u64;
            }
        }
        check(unsafe { archive_write_finish_entry(self.a) } == 0, "Archive write failed.")?;
        Ok(dir)
    }
    pub fn finish(self) -> Result<()> {
        check(unsafe { archive_write_close(self.a) } == 0, "Could not finish the archive.")?;
        Ok(self.file.sync_all()?)
    }
}
