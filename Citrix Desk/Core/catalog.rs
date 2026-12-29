use std::collections::HashSet;
use std::ffi::{c_char, c_void, CString};

// Email is a hint to open Workspace. Never forward the value as a command argument.
fn work_email(text: &str) -> bool {
    let Some((user, host)) = text.trim().split_once('@') else { return false };
    !user.is_empty() && user.len() <= 64 && !user.starts_with('.') && !user.ends_with('.')
        && !user.contains("..")
        && user.chars().all(|c| c.is_alphanumeric() || ".-_+'%".contains(c))
        && host.len() <= 253 && host.contains('.')
        && host.split('.').all(|label| !label.is_empty() && label.len() <= 63
            && !label.starts_with('-') && !label.ends_with('-')
            && label.chars().all(|c| c.is_alphanumeric() || c == '-'))
}

fn unquote(value: &str) -> Option<&str> {
    let s = value.trim();
    match s.chars().next() {
        Some(q @ ('\'' | '"')) => s[1..].strip_suffix(q),
        _ => Some(s),
    }
}

fn resource(line: &str) -> Option<[&str; 3]> {
    let [id, name, folder] = if line.contains('\t') {
        let mut fields = line.split('\t');
        [unquote(fields.next()?)?, unquote(fields.next()?)?, unquote(fields.next().unwrap_or(""))?]
    } else {
        let mut rest = line.trim();
        let mut field = || {
            let q = rest.chars().next().filter(|c| matches!(c, '\'' | '"'))?;
            let s = &rest[1..];
            let (i, _) = s.match_indices(q).find(|(i, _)|
                s[i+1..].chars().next().is_none_or(char::is_whitespace))?;
            rest = s[i+1..].trim_start();
            Some(&s[..i])
        };
        [field()?, field()?, field().unwrap_or("")]
    };
    if id.is_empty() { return None }
    Some([id, if name.is_empty() { id } else { name }, folder.trim_matches(['\\', '/'])])
}

fn rows(text: &str, stores: bool, mut emit: impl FnMut([&str; 3])) -> bool {
    let mut seen = HashSet::new();
    for line in text.split(['\r', '\n']) {
        if line.contains('\0') { continue }
        let row = if stores {
            line.split(|c: char| c.is_whitespace() || matches!(c, '\'' | '"'))
                .find(|s| s.get(..8).is_some_and(|p| p.eq_ignore_ascii_case("https://")))
                .map(|url| [url, "", ""])
        } else {
            resource(line)
        };
        if let Some(record) = row {
            if seen.insert(record[0]) {
                // Bound expansion of tiny records into UI objects even within the byte limit.
                if seen.len() > 50_000 { return false }
                emit(record)
            }
        }
    }
    stores || !seen.is_empty() || text.trim().is_empty()
}

type Emit = extern "C" fn(*mut c_void, *const c_char, *const c_char, *const c_char);

// Swift lends its UTF-8 buffer for the duration of each call. Empty buffers may be null.
unsafe fn input<'a>(ptr: *const u8, len: usize) -> Option<&'a str> {
    if len == 0 { return Some("") }
    if ptr.is_null() { return None }
    std::str::from_utf8(unsafe { std::slice::from_raw_parts(ptr, len) }).ok()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn desk_work_email(ptr: *const u8, len: usize) -> bool {
    unsafe { input(ptr, len) }.is_some_and(work_email)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn desk_catalog(ptr: *const u8, len: usize, stores: bool, emit: Emit, ctx: *mut c_void) -> bool {
    let Some(text) = (unsafe { input(ptr, len) }) else { return false };
    rows(text, stores, |row| {
        // rows rejects embedded NULs before this conversion.
        let [id, name, folder] = row.map(|s| CString::new(s).unwrap());
        emit(ctx, id.as_ptr(), name.as_ptr(), folder.as_ptr());
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classify_only_mailboxes() {
        assert!(work_email(" Alex+test@dept.example.org "));
        for bad in ["", "user@host", "@example.org", "a@b@c.org", "a@.example.org",
                    "user:pass@host.example", "https://name@host.org", "a@b.org/login", "a\0@b.org"] {
            assert!(!work_email(bad), "{bad}");
        }
    }

    #[test]
    fn records() {
        assert_eq!(resource("'A's desk' 'Éditeur' '\\Team/'"), Some(["A's desk", "Éditeur", "Team"]));
        assert_eq!(resource("id\t\t\\Folder\\"), Some(["id", "id", "Folder"]));
        assert_eq!(resource("\tname\tfolder"), None);
        assert_eq!(resource("id\t'unclosed"), None);
        assert_eq!(resource("'one' 'unfinished"), None);
        assert_eq!(resource("unquoted text"), None);
        assert!(!rows("'unsafe' 'null\0byte'", false, |_| panic!()));
        assert!(rows(" \r\n", false, |_| panic!()));
        let mut ids = Vec::new();
        assert!(rows("A\tB\rA\tC\r\nΔ\tD", false, |[id, ..]| ids.push(id.to_owned())));
        assert_eq!(ids, ["A", "Δ"]);
    }

    #[test]
    fn cap_expansion() {
        let text: String = (0..=50_000).map(|i| format!("{i}\tName\n")).collect();
        assert!(!rows(&text, false, |_| {}));
    }

    #[test]
    fn store_tokens() {
        let mut urls = Vec::new();
        assert!(rows("Store 'https://a.example/A'\nhttps://a.example/A\n日 HTTPS://b.example\nhttp://c.example", true,
              |[url, ..]| urls.push(url.to_owned())));
        assert_eq!(urls, ["https://a.example/A", "HTTPS://b.example"]);
    }
}
