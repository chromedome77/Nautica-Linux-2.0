use nautica_archive::*;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    env,
    fs::{self, File},
    io::{self, IsTerminal, Read, Write},
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf, absolute},
    process::Command,
};

fn text(file: &Path) -> Result<String> {
    check(file.metadata()?.len() <= 65536, "Oversized metadata.")?;
    Ok(fs::read_to_string(file)?)
}
fn digest(path: &Path) -> Result<String> {
    let result = Command::new("/usr/bin/sha256sum").stdin(regular(path)?).output()?;
    let output = String::from_utf8(result.stdout)?;
    check(result.status.success() && output.len() >= 64, "Could not read package.")?;
    Ok(output[..64].into())
}
fn program(path: &Path) -> Result<()> {
    let mut file = regular(path)?;
    let mut h = [0; 64];
    check(
        file.read_exact(&mut h).is_ok()
            && &h[..6] == b"\x7fELF\x02\x01"
            && matches!(u16::from_le_bytes(h[16..18].try_into()?), 2 | 3)
            && h[18..20] == [62, 0]
            && h[24..32] != [0; 8]
            && h[56..58] != [0; 2]
            && u64::from_le_bytes(h[32..40].try_into()?) < file.metadata()?.len(),
        "This desktop app needs an x86-64 Linux executable.",
    )
}
fn simple(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 85
        && s.as_bytes()[0].is_ascii_alphanumeric()
        && s.bytes().all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
}
fn xml(s: &str) -> Result<String> {
    check(!s.chars().any(char::is_control), "Invalid metadata.")?;
    Ok(s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;"))
}
fn launcher(file: &Path) -> Result<(String, String)> {
    let data = text(file)?;
    let mut fields = HashMap::new();
    let mut main = false;
    for line in data.lines() {
        if line.starts_with('[') {
            main = line == "[Desktop Entry]"
        } else if main && let Some((k, v)) = line.split_once('=') {
            check(fields.insert(k, v).is_none(), "Ambiguous launcher.")?;
        }
    }
    check(
        fields.get("Type") == Some(&"Application")
            && ["Terminal", "Hidden", "NoDisplay", "DBusActivatable"].iter().all(|k| fields.get(k) != Some(&"true")),
        "Only visible, standalone desktop apps are supported.",
    )?;
    let name = *fields.get("Name").ok_or("Missing display name.")?;
    check(
        !name.is_empty()
            && name.len() <= 90
            && !name.starts_with('.')
            && !name.contains(['/', '\\', '"', '$', '%', '\x60']),
        "Unsupported display name.",
    )?;
    xml(name)?;
    let mut command = fields.get("Exec").ok_or("Missing program.")?.split_ascii_whitespace();
    let word = command.next().ok_or("Missing executable.")?;
    check(
        matches!(command.next(), None | Some("%f" | "%F" | "%u" | "%U")) && command.next().is_none(),
        "Launchers with wrappers or custom arguments need a port.",
    )?;
    let exe = word.strip_prefix('/').map_or_else(|| format!("usr/bin/{word}"), String::from);
    let path = Path::new(&exe);
    check(
        clean(&exe)? == exe
            && path.file_name().is_some_and(|v| simple(&v.to_string_lossy()))
            && (path.parent() == Some(Path::new("usr/bin")) || exe.starts_with("opt/")),
        "Invalid executable location.",
    )?;
    Ok((name.into(), exe))
}
fn build(src: &Path, out: &Path) -> Result<&'static str> {
    let ext = src.extension().and_then(|s| s.to_str()).unwrap_or_default();
    let input = format!("App.{ext}");
    let language = match ext {
        "swift" => "Local Swift build",
        "cpp" => "Local C++ build",
        "rs" => "Local Rust build",
        _ => return Err("Choose a single local .swift, .cpp or .rs source file.".into()),
    };
    let tmp = Temp::new(&env::temp_dir())?;
    let mut origin = regular(src)?;
    check(origin.metadata()?.len() <= 4 << 20, "Choose a regular source file under 4 MiB.")?;
    io::copy(&mut origin, &mut File::create_new(tmp.0.join(&input))?)?;
    fs::create_dir(tmp.0.join("out"))?;
    let mut cmd = Command::new("/usr/bin/timeout");
    cmd.args([
        "120",
        "/usr/bin/bwrap",
        "--die-with-parent",
        "--new-session",
        "--unshare-all",
        "--clearenv",
        "--setenv",
        "PATH",
        "/usr/bin",
        "--setenv",
        "HOME",
        "/tmp",
        "--setenv",
        "LC_ALL",
        "C.UTF-8",
        "--ro-bind",
        "/usr",
        "/usr",
        "--symlink",
        "usr/lib",
        "/lib",
        "--symlink",
        "usr/lib",
        "/lib64",
        "--symlink",
        "usr/bin",
        "/bin",
        "--proc",
        "/proc",
        "--dev",
        "/dev",
        "--tmpfs",
        "/tmp",
        "--ro-bind",
    ])
    .arg(tmp.0.join(&input))
    .arg(format!("/{input}"))
    .arg("--bind")
    .arg(tmp.0.join("out"))
    .args(["/out", "--chdir", "/tmp"]);
    match ext {
        "swift" => cmd.args(["/usr/bin/swiftc", "-parse-as-library"]),
        "cpp" => cmd.args(["/usr/bin/g++", "-std=c++20"]),
        _ => {
            if Path::new("/usr/bin/rustc").exists() {
                cmd.arg("/usr/bin/rustc");
            } else {
                cmd.arg("--ro-bind")
                    .arg(Path::new(&env::var("HOME")?).join(".rustup/toolchains/stable-x86_64-unknown-linux-gnu"))
                    .args(["/rust", "/rust/bin/rustc"]);
            }
            cmd.arg("--edition=2024")
        }
    };
    check(
        cmd.arg(format!("/{input}")).args(["-o", "/out/app"]).status()?.success(),
        "Build failed. Check the compiler, source and availability of isolated builds.",
    )?;
    let result = tmp.0.join("out/app");
    check(regular(&result)?.metadata()?.len() <= 256 << 20, "Invalid build product.")?;
    program(&result)?;
    fs::copy(result, out)?;
    Ok(language)
}
fn debian(root: &Path) -> Result<PathBuf> {
    let kind = visit(&root.join("source"), 1 << 30, |i| {
        let out = match i.path.as_str() {
            "debian-binary" => "version",
            s if s.starts_with("data.tar") => "payload",
            s if s.starts_with("control.tar") => "control",
            _ => return Err("Unexpected Debian package member.".into()),
        };
        i.copy(&root.join(out))
    })?;
    check(kind == 0x70000 && text(&root.join("version"))? == "2.0\n", "Invalid Debian package.")?;
    visit(&root.join("control"), 8 << 20, |i| match i.path.as_str() {
        "control" => i.copy(&root.join("info")),
        "md5sums" | "shlibs" | "symbols" => Ok(()),
        _ => Err("Unsupported Debian install hooks or configuration.".into()),
    })?;
    Ok(root.join("payload"))
}
struct Package {
    tmp: Temp,
    format: &'static str,
    desktop: String,
    exe: String,
    name: String,
    version: String,
    method: String,
    checksum: String,
    dependencies: String,
    files: Vec<String>,
}
impl Package {
    fn open(path: &Path) -> Result<Self> {
        let tmp = Temp::new(&env::temp_dir())?;
        let root = &tmp.0;
        let mut file = root.join("source");
        let mut src = regular(path)?;
        let n = src.metadata()?.len();
        check(n <= 1 << 30, "Choose a package under 1 GiB.")?;
        check(
            io::copy(&mut Read::by_ref(&mut src).take(n + 1), &mut File::create_new(&file)?)? == n,
            "Source changed.",
        )?;
        let checksum = digest(&file)?;
        let original = path.file_name().ok_or("Missing name.")?.to_string_lossy();
        let format = if original.ends_with(".deb") {
            file = debian(root)?;
            "Debian"
        } else if original.ends_with(".rpm") {
            let mut magic = [0; 4];
            File::open(&file)?.read_exact(&mut magic)?;
            check(magic == [0xed, 0xab, 0xee, 0xdb], "Missing RPM header.")?;
            "RPM"
        } else if original.ends_with(".ppm") {
            "Pacific"
        } else if original.contains(".pkg.tar") {
            "Pacman"
        } else {
            return Err("Choose .deb, .rpm, .pkg.tar.zst or .ppm.".into());
        };
        let mut files = vec![];
        let mut desktop = String::new();
        let payload = root.join("Files");
        visit(&file, 1 << 30, |i| {
            if i.directory {
                return Ok(());
            }
            let mut path = i.path.as_str();
            if format == "Pacific" {
                if path == "Pacific.json" {
                    return i.copy(&root.join("manifest"));
                }
                path = path.strip_prefix("Files/").ok_or("Invalid Pacific package.")?;
            } else if format == "Pacman" {
                if path == ".PKGINFO" {
                    return i.copy(&root.join("info"));
                }
                if matches!(path, ".BUILDINFO" | ".MTREE") {
                    return Ok(());
                }
            }
            let is_launcher = path.starts_with("usr/share/applications/") && path.ends_with(".desktop");
            check(
                is_launcher
                    || [
                        "usr/bin/",
                        "opt/",
                        "usr/share/icons/",
                        "usr/share/pixmaps/",
                        "usr/share/licenses/",
                        "usr/share/doc/",
                        "usr/share/locale/",
                        "usr/share/metainfo/",
                        "usr/share/appdata/",
                    ]
                    .iter()
                    .any(|s| path.starts_with(s)),
                "This package needs non-app files or system integration. Desktop apps only.",
            )?;
            if is_launcher {
                check(desktop.is_empty(), "Choose a package with one desktop launcher.")?;
                desktop = path.to_owned();
            }
            check(files.len() < 20000, "Too many package files.")?;
            files.push(path.to_string());
            i.copy(&payload.join(path))
        })?;
        check(!desktop.is_empty(), "No standalone desktop launcher was found.")?;
        let (name, exe) = launcher(&payload.join(&desktop))?;
        check(
            files.contains(&exe) && files.iter().all(|f| !f.starts_with("usr/bin/") || f == &exe),
            "Missing executable or extra commands.",
        )?;
        program(&payload.join(&exe))?;
        let mut version = "unknown".to_string();
        let mut dependencies = String::new();
        let mut method = "Imported binary".to_string();
        if matches!(format, "Debian" | "Pacman") {
            let (v, d) = if format == "Debian" { ("Version: ", "Depends: ") } else { ("pkgver = ", "depend = ") };
            let info = text(&root.join("info"))?;
            if let Some(s) = info.lines().filter_map(|s| s.strip_prefix(v)).next_back() {
                version = s.into()
            }
            dependencies = info.lines().filter_map(|s| s.strip_prefix(d)).collect::<Vec<_>>().join(", ");
        } else if format == "Pacific" {
            let m: Value = serde_json::from_str(&text(&root.join("manifest"))?)?;
            check(
                m.as_object().is_some_and(|map| map.values().all(|v| !v.is_array() && !v.is_object()))
                    && m["schema"] == 1
                    && m["desktop"] == desktop
                    && m["program"] == exe
                    && m["digest"] == digest(&payload.join(&exe))?,
                "Pacific package metadata or executable checksum failed.",
            )?;
            let field = |k: &str| m[k].as_str().map(str::to_string).ok_or("Invalid metadata.");
            version = field("version")?;
            dependencies = field("dependencies")?;
            method = field("method")?;
            check(
                matches!(
                    method.as_str(),
                    "Imported binary" | "Local Swift build" | "Local C++ build" | "Local Rust build"
                ),
                "Unknown package type.",
            )?;
        }
        check(
            !version.is_empty() && version.len() <= 80 && dependencies.len() <= 4096,
            "Invalid version or dependencies.",
        )?;
        xml(&version)?;
        Ok(Self { tmp, format, desktop, exe, name, version, method, checksum, dependencies, files })
    }
    fn report(&self) -> Value {
        json!({"name":self.name,"program":self.exe,"version":self.version,"method":self.method,"dependencies":self.dependencies,"checksum":self.checksum,"files":self.files,"format":self.format})
    }
    fn pack(&mut self, dest: &Path, src: Option<&String>) -> Result<()> {
        check(dest.extension().is_some_and(|s| s == "ppm"), "Choose a new .ppm file.")?;
        let root = &self.tmp.0;
        let payload = root.join("Files");
        if let Some(s) = src.filter(|s| !s.is_empty()) {
            self.method = build(Path::new(s), &payload.join(&self.exe))?.into();
            self.dependencies.clear();
        }
        let manifest = json!({"schema":1,"desktop":self.desktop,"program":self.exe,"method":self.method,"version":self.version,"dependencies":self.dependencies,"digest":digest(&payload.join(&self.exe))?});
        fs::write(root.join("metadata"), manifest.to_string())?;
        let stage = Temp::new(dest.parent().ok_or("Choose a new package name.")?)?;
        let archive = stage.0.join("archive");
        let mut writer = Writer::new(&archive, "app.ppm")?;
        writer.add(&root.join("metadata"), "Pacific.json")?;
        for f in &self.files {
            writer.add(&payload.join(f), &format!("Files/{f}"))?;
        }
        writer.finish()?;
        publish(&archive, dest)
    }
    fn install(&self) -> Result<PathBuf> {
        let home = PathBuf::from(env::var("HOME")?);
        check(
            self.format == "Pacific"
                && home.is_absolute()
                && home != Path::new("/")
                && home != Path::new("/home/app")
                && home.canonicalize()? == home,
            "Install a reviewed .ppm in your account’s Applications folder.",
        )?;
        let apps = home.join("Applications");
        fs::create_dir_all(&apps)?;
        check(
            apps.canonicalize()? == apps
                && !apps.to_string_lossy().contains(['\n', '\r', '\t', '"', '$', '%', '\\', '\x60']),
            "Applications must be a local directory.",
        )?;
        let stem = Path::new(&self.desktop).file_stem().unwrap().to_str().unwrap();
        check(simple(stem), "Unsupported desktop identifier.")?;
        let id = format!("local.ppm.App{}", stem.replace(|c: char| !c.is_ascii_alphanumeric(), "-"));
        let target = apps.join(format!("{}.app", self.name));
        let stage = Temp::new(&apps)?;
        let contents = stage.0.join("Contents");
        let resources = contents.join("Resources");
        for f in &self.files {
            let exe = f == &self.exe;
            let out = if exe { contents.join("MacOS/App") } else { resources.join(f) };
            fs::create_dir_all(out.parent().unwrap())?;
            fs::copy(self.tmp.0.join("Files").join(f), &out)?;
            fs::set_permissions(&out, fs::Permissions::from_mode(if exe { 0o700 } else { 0o600 }))?;
        }
        fs::write(resources.join("Receipt.json"), serde_json::to_vec_pretty(&self.report())?)?;
        let mut plist = String::from("<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>");
        for (k, v) in [
            ("CFBundleName", self.name.as_str()),
            ("CFBundleDisplayName", &self.name),
            ("CFBundleIdentifier", &id),
            ("CFBundleShortVersionString", &self.version),
            ("CFBundleVersion", "1"),
            ("CFBundleExecutable", "App"),
            ("CFBundlePackageType", "APPL"),
            ("CFBundleDeveloperName", "Upstream publisher unverified"),
            ("PKConvertedFrom", &format!("Pacific Installer · {}", self.method)),
        ] {
            plist += &format!("<key>{k}</key><string>{}</string>", xml(v)?);
        }
        fs::write(contents.join("Info.plist"), plist + "</dict></plist>")?;
        let mut dir = home;
        for part in [".local", "share", "applications"] {
            dir.push(part);
            if !dir.try_exists()? {
                fs::create_dir(&dir)?
            }
            check(dir.canonicalize()? == dir, "A launcher folder is redirected.")?;
        }
        let registration = Temp::new(&dir)?;
        let launcher = registration.0.join("new");
        fs::write(
            &launcher,
            format!(
                "[Desktop Entry]\nType=Application\nName={}\nExec=/usr/bin/pacific open \"{}\" %F\nTerminal=false\nX-Pacific-Bundle={}\nX-Pacific-Converted=true\nCategories=Utility;\n",
                self.name,
                target.display(),
                target.display()
            ),
        )?;
        publish(&stage.0, &target)?;
        if let Err(e) = publish(&launcher, &dir.join(format!("{id}.desktop"))) {
            publish(&target, &stage.0)?;
            return Err(e);
        }
        Ok(target)
    }
}
fn main() {
    run(|args| {
        check(
            unsafe { libc::geteuid() } != 0 && args.len() >= 2,
            "Use ppm inspect FILE, ppm build FILE DEST.ppm [SOURCE] or ppm install FILE.ppm.",
        )?;
        let mut p = Package::open(Path::new(&args[1]))?;
        match (args[0].as_str(), args.len()) {
            ("inspect", 2) => println!("{:#}", p.report()),
            ("build", 3 | 4) => {
                p.pack(&absolute(&args[2])?, args.get(3))?;
                println!("Created {}", args[2]);
            }
            ("install", 2) => {
                check(
                    p.format == "Pacific" && io::stdin().is_terminal(),
                    "Review a .ppm in an interactive host terminal.",
                )?;
                print!(
                    "{:#}\nUnverified publisher. Install this app in your Applications folder? [y/N] ",
                    p.report()
                );
                io::stdout().flush()?;
                let mut reply = String::new();
                io::stdin().read_line(&mut reply)?;
                check(matches!(reply.trim_end_matches('\n'), "y" | "Y"), "Cancelled.")?;
                println!("Installed {}", p.install()?.display());
            }
            ("pack", 4 | 5) | ("install", 3) => {
                check(args[2] == p.checksum, "The package changed. Inspect it again.")?;
                if args[0] == "pack" {
                    p.pack(&absolute(&args[3])?, args.get(4))?
                } else {
                    print!("{}", p.install()?.display())
                }
            }
            _ => return Err("Invalid package action.".into()),
        }
        Ok(())
    })
}
