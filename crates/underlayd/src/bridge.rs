//! A second network card for the guest, on the Mac's own network: a vmnet
//! interface bridged to one of the Mac's (vmnet.c), whose frames go to and
//! from libkrun over a pair of datagram sockets. The guest asks the
//! network's DHCP server for an address like any other machine there, and
//! is reached at it by the others.
//!
//! macOS lets a process start such an interface without being root if it
//! is signed with the com.apple.security.virtualization entitlement.

use anyhow::{Context, Result, bail};
use std::ffi::CString;
use std::os::fd::{AsRawFd, IntoRawFd, OwnedFd, RawFd};
use std::os::unix::net::UnixDatagram;
use std::path::Path;

unsafe extern "C" {
    fn underlay_vmnet_bridge(ifname: *const libc::c_char, id: *const u8, fd: libc::c_int, mac: *mut u8) -> libc::c_int;
}

/// What a socket may hold for the other end to read. A full one drops
/// frames, as a card's ring does.
const QUEUE: libc::c_int = 4 << 20;
/// The largest datagram a socket takes, which macOS has at 2048 bytes
/// until told otherwise: room for any frame vmnet hands over.
const FRAME: libc::c_int = 64 << 10;

/// Starts the bridge on the Mac's interface `ifname`. Returns libkrun's
/// socket and the MAC address the guest's card is to have: the network
/// only carries frames from that one.
pub fn start(ifname: &str, disk: &Path) -> Result<(RawFd, [u8; 6])> {
    let (ours, theirs) = UnixDatagram::pair().context("socketpair")?;
    for s in [&ours, &theirs] {
        set(s, libc::SO_SNDBUF, FRAME)?;
        set(s, libc::SO_RCVBUF, QUEUE)?;
    }
    let name = CString::new(ifname)?;
    let id = interface_id(disk, ifname);
    let mut mac = [0u8; 6];
    // The shim keeps its socket for as long as the process lives.
    let ours = OwnedFd::from(ours).into_raw_fd();
    // SAFETY: a C string and two arrays of the sizes the shim reads and
    // writes, all outliving the call; the socket is the shim's from here.
    let status = unsafe { underlay_vmnet_bridge(name.as_ptr(), id.as_ptr(), ours, mac.as_mut_ptr()) };
    if status != 0 {
        // SAFETY: the shim took nothing; the descriptor is still ours.
        unsafe { libc::close(ours) };
        bail!("vmnet would not start the interface (status {status})");
    }
    Ok((OwnedFd::from(theirs).into_raw_fd(), mac))
}

fn set(s: &UnixDatagram, option: libc::c_int, value: libc::c_int) -> Result<()> {
    // SAFETY: an open socket and an int of the size given.
    let r = unsafe {
        libc::setsockopt(
            s.as_raw_fd(),
            libc::SOL_SOCKET,
            option,
            (&value as *const libc::c_int).cast(),
            size_of::<libc::c_int>() as libc::socklen_t,
        )
    };
    if r != 0 {
        return Err(std::io::Error::last_os_error()).context("setsockopt");
    }
    Ok(())
}

/// vmnet gives an interface the MAC address it gave the same identifier
/// before. One identifier for a machine's disk and the interface it is
/// bridged to, so the network's DHCP server knows the machine again.
fn interface_id(disk: &Path, ifname: &str) -> [u8; 16] {
    let disk = disk.canonicalize().unwrap_or_else(|_| disk.to_path_buf());
    let key = [disk.as_os_str().as_encoded_bytes(), b"\0", ifname.as_bytes()].concat();
    let mut id = [0u8; 16];
    id[..8].copy_from_slice(&fnv1a(&key, 0xcbf2_9ce4_8422_2325).to_be_bytes());
    id[8..].copy_from_slice(&fnv1a(&key, 0x6c62_272e_07bb_0142).to_be_bytes());
    // The form of a random UUID, which is what vmnet expects to be given.
    id[6] = id[6] & 0x0f | 0x40;
    id[8] = id[8] & 0x3f | 0x80;
    id
}

fn fnv1a(bytes: &[u8], basis: u64) -> u64 {
    bytes.iter().fold(basis, |h, &b| (h ^ u64::from(b)).wrapping_mul(0x0000_0100_0000_01b3))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_identifier_is_the_machines_and_the_interfaces() {
        let a = interface_id(Path::new("/nowhere/a/disk.img"), "en0");
        assert_eq!(a, interface_id(Path::new("/nowhere/a/disk.img"), "en0"));
        assert_ne!(a, interface_id(Path::new("/nowhere/b/disk.img"), "en0"));
        assert_ne!(a, interface_id(Path::new("/nowhere/a/disk.img"), "en1"));
        assert_eq!(a[6] >> 4, 4);
        assert_eq!(a[8] >> 6, 2);
    }
}
