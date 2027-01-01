use std::{
    env,
    fs::{self, File},
    io::{self, Write},
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf, absolute},
    process::{Command, Stdio},
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
unsafe extern "C" {
    fn umask(mode: u32) -> u32;
    fn geteuid() -> u32;
}
fn check(ok: bool, msg: &'static str) -> Result<()> {
    if ok { Ok(()) } else { Err(msg.into()) }
}
fn private(dir: &Path) -> Result<()> {
    let meta = dir.symlink_metadata()?;
    check(
        meta.is_dir() && meta.uid() == unsafe { geteuid() } && meta.mode() & 0o7777 == 0o700,
        "Expected an owner-only signing directory.",
    )
}
fn regular(path: &Path) -> bool {
    path.symlink_metadata().is_ok_and(|s| s.is_file())
}
fn missing(path: &Path) -> bool {
    path.symlink_metadata().is_err_and(|e| e.kind() == io::ErrorKind::NotFound)
}
fn signature(path: &Path) -> PathBuf {
    let mut s = path.as_os_str().to_owned();
    s.push(".sig");
    s.into()
}
fn fingerprint(s: &str) -> bool {
    s.len() == 40 && s.bytes().all(|b| b.is_ascii_hexdigit() && !b.is_ascii_lowercase())
}
fn identity(s: &str) -> bool {
    let Some((name, email)) = s.strip_suffix('>').and_then(|v| v.split_once(" <")) else { return false };
    name.as_bytes().first().is_some_and(u8::is_ascii_alphanumeric)
        && name.bytes().all(|b| b.is_ascii_alphanumeric() || b". _+-".contains(&b))
        && email.split_once('@').is_some_and(|(a, b)| !a.is_empty() && !b.is_empty())
        && !email.chars().any(|c| c.is_whitespace() || c.is_control() || matches!(c, '<' | '>'))
}
struct Signer {
    ring: PathBuf,
    pin: PathBuf,
    name: String,
}
impl Signer {
    fn gpg(&self) -> Command {
        let mut cmd = Command::new("/usr/bin/gpg");
        cmd.arg("--homedir").arg(&self.ring).args(["--no-options", "--no-auto-key-retrieve"]);
        cmd
    }
    fn init(&self) -> Result<()> {
        check(missing(&self.pin), "A signing key is already pinned.")?;
        fs::create_dir_all(&self.ring)?;
        private(&self.ring)?;
        let find = || self.gpg().args(["--batch", "--with-colons", "--list-secret-keys", &self.name]).output();
        if !find()?.status.success() {
            check(
                self.gpg().args(["--quick-generate-key", &self.name, "ed25519", "sign", "0"]).status()?.success(),
                "Unable to create a signing key.",
            )?;
        }
        let result = find()?;
        let data = String::from_utf8(result.stdout)?;
        let keys: Vec<_> =
            data.lines().filter(|s| s.starts_with("fpr:")).filter_map(|s| s.split(':').nth(9)).collect();
        check(
            result.status.success() && keys.len() == 1 && fingerprint(keys[0]),
            "Expected one dedicated signing key.",
        )?;
        let mut f = File::create_new(&self.pin)?;
        writeln!(f, "{}", keys[0])?;
        f.sync_all()?;
        println!("Local signing fingerprint  {}", keys[0]);
        Ok(())
    }
    fn key(&self) -> Result<String> {
        private(&self.ring)?;
        check(regular(&self.pin), "Initialize the local signing key first.")?;
        let key = fs::read_to_string(&self.pin)?.trim_end_matches('\n').to_owned();
        check(fingerprint(&key), "Invalid signing pin.")?;
        Ok(key)
    }
    fn archive(&self, file: &Path) -> Result<()> {
        check(
            regular(file) && file.as_os_str().as_encoded_bytes().ends_with(b".pkg.tar.zst"),
            "Expected an ordinary package archive.",
        )?;
        let out = Command::new("/usr/bin/bsdtar").arg("-xOf").arg(file).arg(".PKGINFO").output()?;
        let info = String::from_utf8(out.stdout)?;
        check(
            out.status.success()
                && info.lines().filter_map(|s| s.strip_prefix("packager = ")).eq([self.name.as_str()]),
            "The packager differs from your configured identity.",
        )
    }
    fn verify(&self, file: &Path, key: &str) -> Result<()> {
        let sig = signature(file);
        check(regular(&sig), "Detached signature missing.")?;
        check(regular(file), "Expected an ordinary package archive.")?;
        let result = self.gpg().args(["--batch", "--status-fd", "1", "--verify"]).arg(sig).arg(file).output()?;
        check(result.status.success(), "Signature check failed.")?;
        let mut valid = 0;
        for line in std::str::from_utf8(&result.stdout)?.lines().filter_map(|s| s.strip_prefix("[GNUPG:] ")) {
            let mut fields = line.split_ascii_whitespace();
            match fields.next() {
                Some("VALIDSIG") => {
                    check(fields.next() == Some(key), "Signature does not match the pinned key.")?;
                    valid += 1
                }
                Some("EXPSIG" | "EXPKEYSIG" | "REVKEYSIG" | "BADSIG" | "ERRSIG") => {
                    return Err("Unusable signature.".into());
                }
                _ => (),
            }
        }
        check(valid == 1, "Expected one pinned signature.")?;
        self.archive(file)?;
        println!("{key}");
        Ok(())
    }
    fn sign(&self, file: &Path, key: &str) -> Result<()> {
        self.archive(file)?;
        let sig = signature(file);
        check(missing(&sig), "Preserving existing signature.")?;
        let output = File::create_new(&sig)?;
        let status = self
            .gpg()
            .args(["--local-user", &format!("{key}!"), "--output", "-", "--detach-sign"])
            .arg(file)
            .stdout(Stdio::from(output))
            .status();
        if !status.is_ok_and(|s| s.success()) {
            let _ = fs::remove_file(sig);
            return Err("Signing failed.".into());
        }
        self.verify(file, key)
    }
    fn build(&self, store: &Path) -> Result<()> {
        check(regular(Path::new("PKGBUILD")), "Run in a reviewed packaging directory.")?;
        if missing(&self.pin) {
            self.init()?
        }
        let key = self.key()?;
        fs::create_dir_all(store)?;
        private(store)?;
        let uid = fs::read_to_string("/proc/sys/kernel/random/uuid")?;
        let dest = store.join(format!("build.{}", uid.trim()));
        fs::create_dir(&dest)?;
        check(
            Command::new("/usr/bin/makepkg")
                .arg("--nosign")
                .env("PACKAGER", &self.name)
                .env("PKGDEST", &dest)
                .env("PKGEXT", ".pkg.tar.zst")
                .status()?
                .success(),
            "Build failed.",
        )?;
        private(&dest)?;
        let mut packages = vec![];
        for e in fs::read_dir(&dest)? {
            let entry = e?;
            if entry.file_name().as_encoded_bytes().ends_with(b".pkg.tar.zst") {
                let target = store.join(entry.file_name());
                check(
                    missing(&target) && missing(&signature(&target)),
                    "Build exists. Increment the local release.",
                )?;
                packages.push((entry.path(), target));
            }
        }
        check(!packages.is_empty(), "No package created.")?;
        for (p, _) in &packages {
            self.sign(p, &key)?
        }
        for (p, target) in &packages {
            fs::hard_link(p, target)?;
            if let Err(e) = fs::hard_link(signature(p), signature(target)) {
                fs::remove_file(target)?;
                return Err(e.into());
            }
            self.verify(target, &key)?;
            println!("Signed  {}", target.display());
        }
        for (p, _) in packages {
            fs::remove_file(signature(&p))?;
            fs::remove_file(p)?
        }
        fs::remove_dir(dest)?;
        Ok(())
    }
}
fn run() -> Result<()> {
    unsafe {
        umask(0o077);
        env::set_var("PATH", "/usr/bin");
        env::set_var("LC_ALL", "C");
    }
    let home = PathBuf::from(env::var_os("HOME").ok_or("Missing home folder.")?);
    check(home.is_absolute() && unsafe { geteuid() } != 0, "Run from a desktop account.")?;
    let conf = home.join(".config/nautica-package-monitor");
    private(&conf)?;
    let id = conf.join("repackager");
    check(regular(&id), "Set the local repackager identity first.")?;
    let name = fs::read_to_string(id)?.trim_end_matches('\n').to_owned();
    check(identity(&name), "Expected a display name and email address.")?;
    let signer = Signer { ring: conf.join("signing"), pin: conf.join("fingerprint"), name };
    let args = env::args_os().skip(1).collect::<Vec<_>>();
    match (args.first().and_then(|s| s.to_str()), args.len()) {
        (Some("init"), 1) => signer.init(),
        (Some("build"), 1) => signer.build(&home.join(".local/state/nautica-package-monitor/repacked")),
        (Some(op @ ("verify" | "sign")), 2) => {
            let path = absolute(&args[1])?;
            let key = signer.key()?;
            if op == "verify" { signer.verify(&path, &key) } else { signer.sign(&path, &key) }
        }
        _ => Err("Choose init, build, sign FILE or verify FILE.".into()),
    }
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1)
    }
}
