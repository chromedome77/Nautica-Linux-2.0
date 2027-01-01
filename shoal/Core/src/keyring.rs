use super::*;
use std::io::{IsTerminal, Read};
type Ptr = *mut c_void;
type Str = *const c_char;
#[repr(C)]
struct List {
    item: Ptr,
    next: *mut List,
    prev: *mut List,
}
#[link(name = "secret-1")]
unsafe extern "C" {
    fn secret_schema_new(id: Str, flags: i32, ...) -> Ptr;
    fn secret_schema_unref(schema: Ptr);
    fn secret_password_search_sync(schema: Ptr, flags: i32, cancel: Ptr, error: *mut Ptr, ...) -> *mut List;
    fn secret_retrievable_get_attributes(item: Ptr) -> Ptr;
    fn secret_password_store_sync(
        schema: Ptr,
        collection: Str,
        label: Str,
        password: Str,
        cancel: Ptr,
        error: *mut Ptr,
        ...
    ) -> i32;
    fn secret_password_clear_sync(schema: Ptr, cancel: Ptr, error: *mut Ptr, ...) -> i32;
    fn secret_password_lookup_nonpageable_sync(schema: Ptr, cancel: Ptr, error: *mut Ptr, ...) -> *mut c_char;
    fn secret_password_free(s: *mut c_char);
    fn g_hash_table_lookup(table: Ptr, k: Str) -> Str;
    fn g_hash_table_unref(table: Ptr);
    fn g_list_free_full(list: *mut List, f: unsafe extern "C" fn(Ptr));
    fn g_error_free(e: Ptr);
}
#[link(name = "gobject-2.0")]
unsafe extern "C" {
    fn g_object_unref(p: Ptr);
}
struct Schema(Ptr);
impl Drop for Schema {
    fn drop(&mut self) {
        unsafe { secret_schema_unref(self.0) }
    }
}
const END: Str = ptr::null();
const NONE: Ptr = ptr::null_mut();
const STORE: Str = c"store".as_ptr();
const SHOAL: Str = c"shoal".as_ptr();
const KEY: Str = c"variable".as_ptr();
fn valid(s: &str) -> bool {
    s.rsplit_once('_').is_some_and(|(prefix, kind)| {
        matches!(kind, "KEY" | "TOKEN" | "SECRET" | "PASSWORD")
            && prefix.len() <= 91
            && prefix.as_bytes().first().is_some_and(u8::is_ascii_uppercase)
            && prefix.bytes().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == b'_')
    })
}
fn checked(err: Ptr) -> Result<()> {
    if err.is_null() {
        return Ok(());
    }
    unsafe {
        g_error_free(err);
    }
    Err("Keyring unavailable or locked. Unlock the account keyring and try again.".into())
}
struct Input([u8; 4097]);
impl Drop for Input {
    fn drop(&mut self) {
        unsafe {
            libc::explicit_bzero(self.0.as_mut_ptr().cast(), self.0.len());
        }
    }
}
pub fn handle(a: &[String], mask: u32) -> Result<()> {
    check(
        unsafe { libc::setrlimit(libc::RLIMIT_CORE, &libc::rlimit { rlim_cur: 0, rlim_max: 0 }) } == 0,
        "Cannot disable core dumps.",
    )?;
    let runtime = runtime();
    let seat = env::var_os("XDG_RUNTIME_DIR").is_some_and(|s| {
        s.as_encoded_bytes().starts_with(runtime.join("pacific-seat-").as_os_str().as_encoded_bytes())
    });
    if account() && (seat || (env::var_os("DBUS_SESSION_BUS_ADDRESS").is_none() && native())) {
        let bus = runtime.join("bus");
        check(bus.metadata()?.file_type().is_socket(), "No account keyring bus.")?;
        unsafe {
            env::set_var("DBUS_SESSION_BUS_ADDRESS", format!("unix:path={}", bus.display()));
        }
    }
    let schema = Schema(unsafe { secret_schema_new(c"org.nautica.Shoal".as_ptr(), 0, STORE, 0i32, KEY, 0i32, END) });
    check(!schema.0.is_null(), "Keyring schema unavailable.")?;
    let mut error = NONE;
    if a[0] == "keys" {
        let mut rows = Map::new();
        unsafe {
            let list = secret_password_search_sync(schema.0, 2, NONE, &mut error, STORE, SHOAL, END);
            checked(error)?;
            let mut node = list;
            while !node.is_null() {
                let attrs = secret_retrievable_get_attributes((*node).item);
                if !attrs.is_null() {
                    let value = g_hash_table_lookup(attrs, KEY);
                    if !value.is_null()
                        && let Ok(name) = CStr::from_ptr(value).to_str()
                        && valid(name)
                    {
                        rows.insert(name.into(), json!({"kind":"key","value":"System keyring"}));
                    }
                    g_hash_table_unref(attrs);
                }
                node = (*node).next;
            }
            g_list_free_full(list, g_object_unref);
        }
        print!("{}", Value::Object(rows));
        return Ok(());
    }
    check(a.len() >= 2 && valid(&a[1]), "Use an uppercase name ending in _KEY, _TOKEN, _SECRET or _PASSWORD.")?;
    let name = CString::new(a[1].as_bytes())?;
    let key = name.as_ptr();
    match a[0].as_str() {
        "store" => {
            check(a.len() == 2 && !std::io::stdin().is_terminal(), "Enter the key in Shoal settings.")?;
            let mut buf = Input([0; 4097]);
            let mut n = 0;
            let mut input = std::io::stdin().lock();
            while n < buf.0.len() {
                let count = input.read(&mut buf.0[n..])?;
                if count == 0 {
                    break;
                }
                n += count;
            }
            check(
                (1..=4096).contains(&n)
                    && std::str::from_utf8(&buf.0[..n]).is_ok_and(|v| !v.contains(['\r', '\n', '\0'])),
                "Enter a single key of up to 4096 bytes.",
            )?;
            let title = CString::new(format!("Shoal · {}", a[1]))?;
            let saved = unsafe {
                secret_password_store_sync(
                    schema.0,
                    c"default".as_ptr(),
                    title.as_ptr(),
                    buf.0.as_ptr().cast(),
                    NONE,
                    &mut error,
                    STORE,
                    SHOAL,
                    KEY,
                    key,
                    END,
                )
            };
            drop(buf);
            checked(error)?;
            check(saved != 0, "Keyring unavailable or locked.")
        }
        "forget" => {
            let removed =
                unsafe { secret_password_clear_sync(schema.0, NONE, &mut error, STORE, SHOAL, KEY, key, END) };
            checked(error)?;
            check(removed != 0, "Could not remove this key. Check the keyring.")
        }
        "inject" if a.len() >= 3 => {
            let mut cmd = Command::new(binary(&a[2])?);
            cmd.args(&a[3..]);
            let v = unsafe {
                secret_password_lookup_nonpageable_sync(schema.0, NONE, &mut error, STORE, SHOAL, KEY, key, END)
            };
            checked(error)?;
            check(!v.is_null(), "No saved key by that name.")?;
            let result = unsafe { libc::setenv(key, v, 1) };
            unsafe {
                secret_password_free(v);
            }
            check(result == 0, "Could not prepare this command.")?;
            launch(cmd, mask)
        }
        _ => Err("Use with-key NAME command [arguments].".into()),
    }
}
