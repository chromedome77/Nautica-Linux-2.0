use crate::Result;
use std::{
    ffi::{CStr, CString, c_char, c_int, c_uint, c_ulong, c_void},
    ptr,
};

type Handle = *mut c_void;
#[link(name = "virt")]
unsafe extern "C" {
    fn virSetErrorFunc(data: Handle, handler: extern "C" fn(Handle, Handle));
    fn virGetLastErrorMessage() -> *const c_char;
    fn virGetLastErrorCode() -> c_int;
    fn virConnectOpen(uri: *const c_char) -> Handle;
    fn virConnectClose(c: Handle) -> c_int;
    fn virConnectGetLibVersion(c: Handle, v: *mut c_ulong) -> c_int;
    fn virDomainLookupByUUIDString(c: Handle, id: *const c_char) -> Handle;
    fn virDomainCreateXML(c: Handle, xml: *const c_char, flags: c_uint) -> Handle;
    fn virDomainFree(vm: Handle) -> c_int;
    fn virDomainGetState(vm: Handle, state: *mut c_int, reason: *mut c_int, flags: c_uint) -> c_int;
    fn virDomainSuspend(vm: Handle) -> c_int;
    fn virDomainResume(vm: Handle) -> c_int;
    fn virDomainShutdownFlags(vm: Handle, flags: c_uint) -> c_int;
    fn virDomainGetXMLDesc(vm: Handle, flags: c_uint) -> *mut c_char;
}

pub struct Session(Handle);
pub struct Domain(Handle);
impl Drop for Session {
    fn drop(&mut self) {
        unsafe {
            virConnectClose(self.0);
        }
    }
}
impl Drop for Domain {
    fn drop(&mut self) {
        unsafe {
            virDomainFree(self.0);
        }
    }
}
fn failure() -> Box<dyn std::error::Error> {
    let msg = unsafe { virGetLastErrorMessage() };
    if msg.is_null() {
        return "libvirt operation failed".into();
    }
    unsafe { CStr::from_ptr(msg) }.to_string_lossy().into_owned().into()
}
fn check(rc: c_int) -> Result<()> {
    if rc < 0 { Err(failure()) } else { Ok(()) }
}
impl Session {
    pub fn open(uri: &CStr) -> Result<Self> {
        extern "C" fn quiet(_: Handle, _: Handle) {}
        unsafe {
            virSetErrorFunc(ptr::null_mut(), quiet);
        }
        let c = unsafe { virConnectOpen(uri.as_ptr()) };
        if c.is_null() { Err(failure()) } else { Ok(Self(c)) }
    }
    pub fn version(&self) -> Result<String> {
        let mut v = 0;
        check(unsafe { virConnectGetLibVersion(self.0, &mut v) })?;
        Ok(format!("{}.{}.{}", v / 1000000, v / 1000 % 1000, v % 1000))
    }
    pub fn find(&self, id: &str) -> Result<Option<Domain>> {
        const VIR_ERR_NO_DOMAIN: i32 = 42;
        let id = CString::new(id)?;
        let p = unsafe { virDomainLookupByUUIDString(self.0, id.as_ptr()) };
        if !p.is_null() {
            Ok(Some(Domain(p)))
        } else if unsafe { virGetLastErrorCode() } == VIR_ERR_NO_DOMAIN {
            Ok(None)
        } else {
            Err(failure())
        }
    }
    pub fn start(&self, xml: &str) -> Result<Domain> {
        let xml = CString::new(xml)?;
        let p = unsafe { virDomainCreateXML(self.0, xml.as_ptr(), 0) };
        if p.is_null() { Err(failure()) } else { Ok(Domain(p)) }
    }
}
impl Domain {
    pub fn state(&self) -> Result<&'static str> {
        let mut s = 0;
        check(unsafe { virDomainGetState(self.0, &mut s, ptr::null_mut(), 0) })?;
        Ok(match s {
            1 => "Running",
            3 => "Paused",
            4 => "Stopping",
            5 => "Off",
            _ => "Check guest",
        })
    }
    pub fn attached(&self) -> Result<bool> {
        let p = unsafe { virDomainGetXMLDesc(self.0, 0) };
        if p.is_null() {
            return Err(failure());
        }
        let yes = unsafe { CStr::from_ptr(p) }.to_bytes().windows(9).any(|s| s == b"<hostdev ");
        unsafe {
            libc::free(p.cast());
        }
        Ok(yes)
    }
    pub fn power(&self, op: &str) -> Result<()> {
        let state = self.state()?;
        check(match (op, state) {
            ("pause", "Running") => unsafe { virDomainSuspend(self.0) },
            ("resume", "Paused") => unsafe { virDomainResume(self.0) },
            ("shutdown", "Running") => unsafe { virDomainShutdownFlags(self.0, 1) }, // ACPI power button
            ("shutdown", _) => return Err("Resume before shutdown".into()),
            _ => return Err(format!("Cannot {op} while {state}").into()),
        })
    }
}
