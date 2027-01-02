use std::{
    io,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
};

pub fn subscribe() -> io::Result<OwnedFd> {
    unsafe {
        let fd = libc::socket(
            libc::AF_NETLINK,
            libc::SOCK_RAW | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK,
            libc::NETLINK_ROUTE,
        );
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        let socket = OwnedFd::from_raw_fd(fd);
        let mut addr: libc::sockaddr_nl = std::mem::zeroed();
        addr.nl_family = libc::AF_NETLINK as _;
        addr.nl_groups = libc::RTMGRP_LINK as _;
        if libc::bind(fd, (&raw const addr).cast(), size_of_val(&addr) as _) != 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(socket)
    }
}

// Notifications only signal a new snapshot. Never apply attributes from the notification.
pub fn drain(socket: &OwnedFd) -> io::Result<()> {
    for _ in 0..64 {
        let n = unsafe { libc::recv(socket.as_raw_fd(), std::ptr::null_mut(), 0, libc::MSG_TRUNC) };
        if n < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::WouldBlock
                || error.raw_os_error() == Some(libc::ENOBUFS)
            {
                break;
            }
            return Err(error);
        }
    }
    Ok(())
}
