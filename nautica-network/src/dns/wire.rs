// The preview handles one IN question and a bounded set of A or AAAA records.
// Never relay opaque packets or use a response name as a pointer into a new packet.
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

#[derive(Debug, Eq, PartialEq, Hash, Clone)]
pub(super) struct Question {
    pub name: String,
    pub kind: u16,
}

fn word(b: &[u8], i: usize) -> Option<u16> {
    Some(u16::from_be_bytes(b.get(i..i + 2)?.try_into().ok()?))
}
fn label(s: &[u8]) -> bool {
    (1..=63).contains(&s.len())
        && s.iter()
            .all(|c| c.is_ascii_alphanumeric() || b"-_".contains(c))
}
impl Question {
    pub fn new(name: &str, kind: u16) -> Option<Self> {
        let name = name.strip_suffix('.').unwrap_or(name);
        (name.len() <= 253 && name.split('.').all(|s| label(s.as_bytes()))).then(|| Self {
            name: name.to_ascii_lowercase(),
            kind,
        })
    }
    pub fn packet(&self, id: [u8; 2]) -> Vec<u8> {
        let mut p = vec![id[0], id[1], 1, 0, 0, 1, 0, 0, 0, 0, 0, 0];
        for part in self.name.split('.') {
            p.push(part.len() as u8);
            p.extend(part.as_bytes());
        }
        p.push(0);
        p.extend(self.kind.to_be_bytes());
        p.extend([0, 1]);
        p
    }
}

pub(super) fn parse(b: &[u8]) -> Option<(Question, usize)> {
    if word(b, 2)? & !0x0130 != 0 || b.get(4..10)? != [0, 1, 0, 0, 0, 0] {
        return None;
    }
    let mut i = 12;
    let mut name = String::new();
    loop {
        let n = *b.get(i)? as usize;
        i += 1;
        if n == 0 {
            break;
        }
        if i + n >= 267 || !label(b.get(i..i + n)?) {
            return None;
        }
        if !name.is_empty() {
            name.push('.')
        }
        name.push_str(std::str::from_utf8(&b[i..i + n]).ok()?);
        i += n;
    }
    let end = i + 4;
    if word(b, i + 2)? != 1 {
        return None;
    }
    match word(b, 10)? {
        0 if end == b.len() => (),
        // Accept a single version-zero OPT. The stub never copies options or asserts AD.
        1 if b.get(end..end + 3)? == [0, 0, 41]
            && word(b, end + 5)? == 0
            && end + 11 + word(b, end + 9)? as usize == b.len() =>
        {
            ()
        }
        _ => return None,
    }
    Some((Question::new(&name, word(b, i)?)?, end))
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Answer {
    Addresses(Vec<IpAddr>, u32),
    Error(u8),
}
pub(super) const FAILURE: Answer = Answer::Error(2);
pub(super) const NXDOMAIN: Answer = Answer::Error(3);
pub(super) const REFUSED: Answer = Answer::Error(5);
pub(super) const EMPTY: Answer = Answer::Error(0);

pub(super) fn reply(query: &[u8], end: usize, a: Answer) -> Vec<u8> {
    let mut p = query[..end].to_vec();
    p[2] = 0x80 | (p[2] & 1);
    p[3] = 0x80;
    p[11] = 0;
    match a {
        Answer::Error(code) => p[3] |= code,
        Answer::Addresses(ips, ttl) => {
            for ip in ips {
                p[7] += 1;
                p.extend([0xc0, 0x0c]);
                p.extend_from_within(end - 4..end);
                p.extend(ttl.to_be_bytes());
                match ip {
                    IpAddr::V4(ip) => {
                        p.extend([0, 4]);
                        p.extend(ip.octets());
                    }
                    IpAddr::V6(ip) => {
                        p.extend([0, 16]);
                        p.extend(ip.octets());
                    }
                }
            }
        }
    }
    p
}

// glibc resolves compressed names within the supplied packet, including pointer loops.
fn name(b: &[u8], pos: &mut usize) -> Option<String> {
    unsafe extern "C" {
        fn dn_expand(
            msg: *const u8,
            end: *const u8,
            src: *const u8,
            dst: *mut libc::c_char,
            len: libc::c_int,
        ) -> libc::c_int;
    }
    let mut dst = [0; 256];
    let start = b.get(*pos..)?.first()? as *const u8;
    let used = unsafe {
        dn_expand(
            b.as_ptr(),
            b.as_ptr_range().end,
            start,
            dst.as_mut_ptr(),
            256,
        )
    };
    if used <= 0 {
        return None;
    }
    *pos += used as usize;
    let text = unsafe { std::ffi::CStr::from_ptr(dst.as_ptr()) }
        .to_str()
        .ok()?;
    Some(Question::new(text, 1)?.name)
}
pub(super) fn matches_question(query: &[u8], b: &[u8]) -> bool {
    b.get(..2) == query.get(..2)
        && word(b, 2).is_some_and(|v| v & 0xf840 == 0x8000)
        && word(b, 4) == Some(1)
        && b.get(12..query.len()) == query.get(12..)
}

pub(super) fn private(name: &str) -> bool {
    name == "vpn.test" || name.ends_with(".vpn.test")
}

pub(super) fn read_answer(query: &[u8], b: &[u8]) -> Option<Answer> {
    if !matches_question(query, b) || b[2] & 2 != 0 || b.get(8..12)? != [0; 4] {
        return None;
    }
    let mut i = query.len();
    let code = b[3] & 15;
    let n = word(b, 6)?;
    if n == 0 && i == b.len() && matches!(code, 0 | 2 | 3 | 4 | 5) {
        return Some(Answer::Error(code));
    }
    if code != 0 || !(1..=16).contains(&n) {
        return None;
    }
    let q = parse(query)?.0;
    let mut chain = vec![q.name];
    let mut ips = Vec::new();
    let mut ttl = 300;
    for _ in 0..n {
        if name(b, &mut i)? != *chain.last()? || word(b, i + 2)? != 1 {
            return None;
        }
        let kind = word(b, i)?;
        let seconds = u32::from_be_bytes(b.get(i + 4..i + 8)?.try_into().ok()?);
        ttl = ttl.min(if seconds > i32::MAX as u32 {
            0
        } else {
            seconds
        });
        let len = word(b, i + 8)? as usize;
        i += 10;
        let end = i + len;
        let data = b.get(i..end)?;
        if kind == 5 && ips.is_empty() {
            let target = name(b, &mut i)?;
            if i != end
                || chain.len() > 8
                || chain.contains(&target)
                || !target.ends_with(".test")
                || private(&target) != private(&chain[0])
                || target == "nautica.test"
                || target.ends_with(".nautica.test")
            {
                return None;
            }
            chain.push(target);
            continue;
        }
        if kind != q.kind || ips.len() >= 8 {
            return None;
        }
        ips.push(match kind {
            1 => IpAddr::V4(Ipv4Addr::from(<[u8; 4]>::try_from(data).ok()?)),
            28 => IpAddr::V6(Ipv6Addr::from(<[u8; 16]>::try_from(data).ok()?)),
            _ => return None,
        });
        i = end;
    }
    (i == b.len() && !ips.is_empty()).then_some(Answer::Addresses(ips, ttl))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reject_unrelated_and_cyclic_answers() {
        let q = Question::new("dock.test", 1).unwrap().packet([2, 3]);
        let mut cycle = q.clone();
        cycle[2] = 0x81;
        cycle[7] = 1;
        cycle.extend([0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 8, 0, 2, 0xc0, 12]);
        assert!(read_answer(&q, &cycle).is_none());
        let mut unrelated = reply(
            &q,
            q.len(),
            Answer::Addresses(vec!["192.0.2.2".parse().unwrap()], 10),
        );
        unrelated[q.len() + 1] = 17;
        assert!(read_answer(&q, &unrelated).is_none());
        unrelated[q.len() + 1] = q.len() as u8;
        assert!(read_answer(&q, &unrelated).is_none());
    }
    #[test]
    fn aliases_cannot_cross_the_tunnel_boundary() {
        for (from, to) in [
            ("dock.test", "dock.vpn.test"),
            ("dock.vpn.test", "dock.test"),
            ("dock.test", "vpn.test"),
            ("dock.test", "boat.test"),
        ] {
            let q = Question::new(from, 1).unwrap().packet([1, 2]);
            let mut r = q.clone();
            r[2] = 0x81;
            r[7] = 2;
            let target = Question::new(to, 1).unwrap().packet([1, 2]);
            let bytes = &target[12..target.len() - 4];
            r.extend([0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 8, 0, bytes.len() as u8]);
            let pos = r.len() as u8;
            r.extend(bytes);
            r.extend([0xc0, pos, 0, 1, 0, 1, 0, 0, 0, 8, 0, 4, 192, 0, 2, 1]);
            assert_eq!(read_answer(&q, &r).is_some(), to == "boat.test");
        }
    }
    #[test]
    fn strict_questions_and_answers() {
        let q = Question::new("Link.Nautica.test.", 1).unwrap();
        let query = q.packet([25, 2]);
        assert_eq!(parse(&query), Some((q, query.len())));
        let ip = Answer::Addresses(vec!["192.0.2.3".parse().unwrap()], 25);
        let b = reply(&query, query.len(), ip.clone());
        assert_eq!(read_answer(&query, &b), Some(ip));
        for n in 0..b.len() {
            assert_eq!(read_answer(&query, &b[..n]), None);
            if n < query.len() {
                assert!(parse(&query[..n]).is_none())
            }
        }
        for i in [
            0,
            2,
            5,
            7,
            9,
            11,
            12,
            query.len() - 1,
            query.len() + 1,
            query.len() + 3,
            query.len() + 11,
        ] {
            let mut bad = b.clone();
            bad[i] ^= 0x02;
            assert!(read_answer(&query, &bad).is_none(), "{i}");
        }
        let mut bad = query.clone();
        bad[12] = 0xc0;
        assert!(parse(&bad).is_none());
        assert!(Question::new("bad..test", 1).is_none());
        assert!(Question::new(&"X".repeat(64), 1).is_none());
    }
}
