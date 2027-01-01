mod keyring;
use serde_json::{Map, Value, json};
use std::{
    env,
    ffi::{CStr, CString, c_char, c_void},
    fs::{self, File, OpenOptions},
    io::Write,
    os::unix::{
        fs::{FileTypeExt, MetadataExt, OpenOptionsExt},
        process::CommandExt,
    },
    path::{Path, PathBuf},
    process::Command,
    ptr,
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn check(ok: bool, msg: &'static str) -> Result<()> {
    if ok { Ok(()) } else { Err(msg.into()) }
}
fn home() -> Result<PathBuf> {
    let root = PathBuf::from(env::var("HOME")?);
    check(root.is_absolute(), "Home folder is unavailable.")?;
    Ok(root)
}
fn account() -> bool {
    let pwd = unsafe { libc::getpwuid(libc::getuid()) };
    !pwd.is_null()
        && env::var_os("PACIFIC_TEST").is_none()
        && env::var_os("HOME")
            .is_some_and(|s| s.as_encoded_bytes() == unsafe { CStr::from_ptr((*pwd).pw_dir) }.to_bytes())
}
fn runtime() -> PathBuf {
    format!("/run/user/{}", unsafe { libc::getuid() }).into()
}
fn native() -> bool {
    env::var("TERM_PROGRAM").as_deref() == Ok("Pacific-Native")
}
fn display(cmd: &mut Command) -> Result<()> {
    if !account() || !native() || env::var_os("WAYLAND_DISPLAY").is_some() || env::var_os("DISPLAY").is_some() {
        return Ok(());
    }
    let mut seat = None;
    for dir in fs::read_dir(runtime())? {
        let entry = dir?;
        if !entry.file_name().as_encoded_bytes().starts_with(b"pacific-seat-") {
            continue;
        }
        let p = entry.path();
        let st = p.symlink_metadata()?;
        if st.is_dir()
            && st.uid() == unsafe { libc::getuid() }
            && st.mode() & 0o077 == 0
            && p.join("wayland-0").symlink_metadata().is_ok_and(|s| s.file_type().is_socket() && s.uid() == st.uid())
        {
            check(seat.is_none(), "More than one desktop is active. Start this app from Applications.")?;
            seat = Some(p);
        }
    }
    cmd.env("XDG_RUNTIME_DIR", seat.ok_or("No active desktop found.")?).env("WAYLAND_DISPLAY", "wayland-0");
    Ok(())
}
fn label(s: &str) -> bool {
    s.len() <= 48
        && s.as_bytes().first().is_some_and(u8::is_ascii_alphabetic)
        && s.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_".contains(&b))
}
fn visible(s: &str) -> bool {
    !s.is_empty() && s.len() <= 4096 && !s.bytes().any(|b| b < 32 || b == 127)
}
fn path(s: &str) -> Result<PathBuf> {
    let value = if let Some(rel) = s.strip_prefix("~/") {
        home()?.join(rel.trim_start_matches('/'))
    } else {
        PathBuf::from(s)
    };
    check(value.is_absolute(), "Choose a full path or start with ~/.")?;
    Ok(value)
}
fn binary(s: &str) -> Result<PathBuf> {
    let valid = |p: &Path| {
        p.is_file()
            && CString::new(p.as_os_str().as_encoded_bytes())
                .is_ok_and(|v| unsafe { libc::access(v.as_ptr(), libc::X_OK) == 0 })
    };
    if s.contains('/') {
        let p = path(s)?;
        check(valid(&p), "Choose an executable file.")?;
        return Ok(p);
    }
    env::split_paths(&env::var_os("PATH").unwrap_or_default())
        .filter(|d| d.is_absolute())
        .map(|d| d.join(s))
        .find(|p| valid(p))
        .ok_or_else(|| "Command not found. Choose a program in Apps first or use its full path.".into())
}
#[link(name = "glib-2.0")]
unsafe extern "C" {
    fn g_shell_parse_argv(
        cmd: *const c_char,
        count: *mut i32,
        argv: *mut *mut *mut c_char,
        err: *mut *mut c_void,
    ) -> i32;
    fn g_strfreev(args: *mut *mut c_char);
}
fn alias(s: &str) -> Result<Vec<String>> {
    let lower = s.to_ascii_lowercase();
    check(
        !["api-key", "api_key", "apikey", "token", "password", "secret"]
            .iter()
            .any(|k| lower.contains(&format!("{k}=")) || lower.contains(&format!("{k} ")))
            && !lower.contains("bearer ")
            && !lower
                .as_bytes()
                .windows(15)
                .any(|w| w.starts_with(b"sk-") && w[3..].iter().all(u8::is_ascii_alphanumeric)),
        "Use API Keys for credentials.",
    )?;
    check(
        !s.contains([';', '|', '&', '<', '>', '$', '\x60', '\n']),
        "Aliases take a command and quoted arguments. Shell code is disabled.",
    )?;
    let line = CString::new(s)?;
    let mut words = vec![];
    unsafe {
        let mut v = ptr::null_mut();
        let mut n = 0;
        check(
            g_shell_parse_argv(line.as_ptr(), &mut n, &mut v, ptr::null_mut()) != 0,
            "Check the command and its quotes.",
        )?;
        for i in 0..n {
            words.push(CStr::from_ptr(*v.add(i as usize)).to_string_lossy().into_owned())
        }
        g_strfreev(v);
    }
    let first = words.first_mut().ok_or("Missing command.")?;
    *first = binary(first)?.into_os_string().into_string().map_err(|_| "Invalid executable name.")?;
    Ok(words)
}
fn entry(kind: &str, name: &str, value: &str) -> Result<Value> {
    check(label(name), "Start with a letter. Use only letters, digits, hyphens or underscores.")?;
    check(visible(value), "Enter a single line.")?;
    let reserved = "shoal shoal-help go up back forward take with-key shortcuts app cd exit let set if else end and or not function return for while begin switch case break continue exec command builtin time true false";
    if kind != "folder" {
        check(
            !name.starts_with("fish_") && !reserved.split(' ').any(|s| s == name),
            "That name belongs to the shell.",
        )?;
    }
    if kind == "alias" {
        return Ok(json!({"kind":kind,"value":value,"args":alias(value)?}));
    }
    let p = path(value)?;
    let words = match kind {
        "folder" => {
            check(p.is_dir(), "Choose an existing folder.")?;
            json!([])
        }
        "app" if p.extension().is_some_and(|e| e == "app") && p.join("Contents/Info.plist").is_file() => {
            json!(["/usr/bin/pacific", "open", p])
        }
        "app" => json!([binary(p.to_str().ok_or("Invalid path.")?)?]),
        _ => return Err("Unknown shortcut type.".into()),
    };
    Ok(json!({"kind":kind,"value":p,"args":words}))
}
fn launch(mut cmd: Command, mask: u32) -> Result<()> {
    unsafe {
        libc::umask(mask);
    }
    Err(cmd.exec().into())
}
fn store(a: &[String], mask: u32) -> Result<()> {
    let op = a.first().ok_or("Expected an operation.")?.as_str();
    if matches!(op, "keys" | "store" | "forget" | "inject") {
        return keyring::handle(a, mask);
    }
    let write = matches!(op, "save" | "remove");
    let config = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or(home()?.join(".config"))
        .join("shoal");
    fs::create_dir_all(&config)?;
    let dir = OpenOptions::new().read(true).custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW).open(&config)?;
    let st = dir.metadata()?;
    check(st.uid() == unsafe { libc::getuid() } && st.mode() & 0o022 == 0, "Shoal needs a private settings folder.")?;
    if write {
        dir.lock()?
    } else {
        dir.lock_shared()?
    }
    let file = config.join("shortcuts.json");
    let mut rows = match OpenOptions::new().read(true).custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK).open(&file) {
        Ok(f) => {
            let st = f.metadata()?;
            check(
                st.is_file()
                    && st.uid() == unsafe { libc::getuid() }
                    && st.mode() & 0o077 == 0
                    && st.len() <= 1048576,
                "Check shortcuts.json permissions and size.",
            )?;
            serde_json::from_reader::<_, Map<String, Value>>(f)?
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Map::new(),
        Err(e) => return Err(e.into()),
    };
    for (name, row) in &rows {
        check(
            label(name)
                && row["value"].as_str().is_some_and(visible)
                && matches!(row["kind"].as_str(), Some("app" | "alias" | "folder")),
            "Invalid saved shortcut.",
        )?;
    }
    match op {
        "names" => {
            for (name, row) in &rows {
                println!("{}\t{name}", row["kind"].as_str().unwrap())
            }
            return Ok(());
        }
        "location" | "run" => {
            let row = a.get(1).and_then(|name| rows.get(name)).ok_or("Shortcut not found. Try shortcuts.")?;
            if op == "location" {
                check(row["kind"] == "folder", "Choose a folder shortcut.")?;
                println!("{}", row["value"].as_str().unwrap());
                return Ok(());
            }
            let words: Vec<String> = serde_json::from_value(row["args"].clone())?;
            let first = words.first().ok_or("Use go for folders.")?;
            check(Path::new(first).is_absolute(), "Missing executable.")?;
            let mut cmd = Command::new(first);
            if row["kind"] == "app" && words.len() == 3 && first == "/usr/bin/pacific" {
                display(&mut cmd)?;
            }
            cmd.args(&words[1..]).args(&a[2..]);
            return launch(cmd, mask);
        }
        "save" | "remove" => {
            check(a.len() == if op == "save" { 5 } else { 4 }, "Invalid settings request.")?;
            let (kind, name) = (&a[1], &a[2]);
            if let Some(old) = rows.get(name) {
                check(
                    old["kind"] == *kind && old["value"] == a[3],
                    "That name is taken or has changed. Refresh first.",
                )?;
            } else {
                check(a[3].is_empty() && op == "save", "The shortcut was removed. Refresh first.")?;
            }
            if op == "save" {
                rows.insert(name.clone(), entry(kind, name, &a[4])?);
            } else {
                rows.remove(name);
            }
            let mut bytes = serde_json::to_vec_pretty(&rows)?;
            bytes.push(b'\n');
            check(bytes.len() <= 1048576, "Too many shortcuts.")?;
            let tmp = config.join(format!("shortcuts.json.{}", std::process::id()));
            let mut f = File::create_new(&tmp)?;
            if let Err(e) = f.write_all(&bytes).and_then(|_| f.sync_all()).and_then(|_| fs::rename(&tmp, &file)) {
                let _ = fs::remove_file(tmp);
                return Err(e.into());
            }
            dir.sync_all()?;
        }
        "list" => (),
        _ => return Err("Unknown operation.".into()),
    }
    for row in rows.values_mut() {
        row.as_object_mut().unwrap().remove("args");
    }
    print!("{}", Value::Object(rows));
    Ok(())
}
fn main() {
    let mask = unsafe { libc::umask(0o077) };
    if let Err(e) = store(&env::args().skip(1).collect::<Vec<_>>(), mask) {
        if e.is::<serde_json::Error>() {
            eprintln!("Shoal: Cannot read settings. Check shortcuts.json.")
        } else {
            eprintln!("Shoal: {e}")
        }
        std::process::exit(1)
    }
}
