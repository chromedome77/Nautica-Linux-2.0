// The preview handles one IN question and at most one direct A or AAAA answer.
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Answer {
    Address(IpAddr, u32),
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
        Answer::Address(ip, ttl) => {
            p[7] = 1;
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
    p
}

// Upstream must echo the transaction and question. Unsupported layouts fail closed.
pub(super) fn read_answer(query: &[u8], b: &[u8]) -> Option<Answer> {
    let end = query.len();
    if b.get(..2)? != query.get(..2)?
        || word(b, 2)? & 0xfa40 != 0x8000
        || word(b, 4)? != 1
        || b.get(8..12)? != [0; 4]
        || b.get(12..end)? != query.get(12..end)?
    {
        return None;
    }
    let code = b[3] & 15;
    if word(b, 6)? == 0 && b.len() == end && matches!(code, 0 | 2 | 3 | 4 | 5) {
        return Some(Answer::Error(code));
    }
    if code != 0
        || word(b, 6)? != 1
        || word(b, end)? != 0xc00c
        || b.get(end + 2..end + 6)? != query.get(end - 4..)?
    {
        return None;
    }
    let ttl = u32::from_be_bytes(b.get(end + 6..end + 10)?.try_into().ok()?);
    let data = b.get(end + 12..)?;
    let ip = match (word(query, end - 4)?, word(b, end + 10)?) {
        (1, 4) => IpAddr::V4(Ipv4Addr::from(<[u8; 4]>::try_from(data).ok()?)),
        (28, 16) => IpAddr::V6(Ipv6Addr::from(<[u8; 16]>::try_from(data).ok()?)),
        _ => return None,
    };
    Some(Answer::Address(
        ip,
        if ttl > i32::MAX as u32 {
            0
        } else {
            ttl.min(300)
        },
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn strict_questions_and_answers() {
        let q = Question::new("Link.Nautica.test.", 1).unwrap();
        let query = q.packet([25, 2]);
        assert_eq!(parse(&query), Some((q, query.len())));
        let ip = Answer::Address("192.0.2.3".parse().unwrap(), 25);
        let b = reply(&query, query.len(), ip);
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
