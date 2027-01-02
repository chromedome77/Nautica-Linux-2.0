use nautica_network::{Lab, Manager};
use std::{
    io::{Read, Write},
    net::{TcpListener, TcpStream, UdpSocket},
    thread,
    time::Duration,
};

fn main() {
    let mut m = Manager::new(Some(Lab::new().unwrap())).unwrap();
    let fixture = UdpSocket::bind("127.0.0.1:53").unwrap();
    fixture
        .set_read_timeout(Some(Duration::from_secs(3)))
        .unwrap();
    let listener = TcpListener::bind("127.0.0.1:53").unwrap();
    let upstream = thread::spawn(move || {
        for ip in [7, 8, 9] {
            let mut b = [0; 512];
            let (n, peer) = fixture.recv_from(&mut b).unwrap();
            assert_eq!(&b[12..n], b"\x04dock\x04test\0\0\x01\0\x01");
            let mut reply = b[..n].to_vec();
            reply[2] = 0x81;
            reply[3] = 0x80;
            reply[7] = 1;
            reply.extend([0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 192, 0, 2, ip]);
            fixture.send_to(&reply, peer).unwrap();
        }
        let mut b = [0; 512];
        let (n, peer) = fixture.recv_from(&mut b).unwrap();
        b[2] = 0x83;
        fixture.send_to(&b[..n], peer).unwrap();
        let (mut stream, _) = listener.accept().unwrap();
        let mut len = [0; 2];
        stream.read_exact(&mut len).unwrap();
        assert_eq!(u16::from_be_bytes(len) as usize, n);
        let mut response = vec![0; n];
        stream.read_exact(&mut response).unwrap();
        assert_eq!(&response[12..], b"\x05alias\x04test\0\0\x01\0\x01");
        response[2] = 0x81;
        response[7] = 3;
        let target = (response.len() + 12) as u8;
        response.extend([
            0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 10, 0, 7, 4, b'd', b'o', b'c', b'k', 0xc0, 18,
        ]);
        for ip in [12, 13] {
            response.extend([0xc0, target, 0, 1, 0, 1, 0, 0, 0, 90, 0, 4, 192, 0, 2, ip]);
        }
        stream
            .write_all(&(response.len() as u16).to_be_bytes())
            .unwrap();
        stream.write_all(&response).unwrap();
    });
    for (name, ip) in [("One", "192.0.2.10/24"), ("Two", "192.0.2.11/24")] {
        m.run(&[
            "con",
            "add",
            "con-name",
            name,
            "type",
            "ethernet",
            "ifname",
            "lab0",
            "ipv4.method",
            "manual",
            "ipv4.addresses",
            ip,
            "ipv4.dns",
            "127.0.0.1",
        ])
        .unwrap();
    }
    m.run(&["con", "up", "One"]).unwrap();
    assert!(m.run(&["dns", "query", "outside.invalid"]).is_err());
    assert!(m.run(&["dns", "query", "missing.nautica.test"]).is_err());
    assert!(
        m.run(&["dns", "explain", "dock.test"])
            .unwrap()
            .contains("127.0.0.1")
    );
    assert!(
        m.run(&["dns", "statistics"])
            .unwrap()
            .contains("Upstream requests: 0")
    );
    let query = ["dns", "query", "Dock.Test."];
    for _ in 0..2 {
        assert!(m.run(&query).unwrap().contains("192.0.2.7"));
    }
    let stats = m.run(&["dns", "statistics"]).unwrap();
    assert!(stats.contains("Upstream requests: 1") && stats.contains("Cache hits: 1"));
    m.run(&["dns", "flush-caches"]).unwrap();
    assert!(m.run(&query).unwrap().contains("192.0.2.8"));
    m.run(&["con", "up", "Two"]).unwrap();
    assert!(m.run(&query).unwrap().contains("192.0.2.9"));
    let addresses = m.run(&["dns", "query", "alias.test"]).unwrap();
    assert!(
        addresses.contains("192.0.2.12")
            && addresses.contains("192.0.2.13")
            && addresses.contains("TTL 10s")
    );
    upstream.join().unwrap();

    let mut tcp = TcpStream::connect("127.0.0.53:53").unwrap();
    tcp.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
    let q = b"\x13\x37\x01\x00\x00\x01\0\0\0\0\0\0\x04link\x07nautica\x04test\0\0\x01\0\x01";
    tcp.write_all(&(q.len() as u16).to_be_bytes()).unwrap();
    tcp.write_all(q).unwrap();
    let mut len = [0; 2];
    tcp.read_exact(&mut len).unwrap();
    let mut b = vec![0; u16::from_be_bytes(len) as usize];
    tcp.read_exact(&mut b).unwrap();
    assert_eq!(&b[..2], &q[..2]);
    assert!(b.ends_with(&[192, 0, 2, 11]));
    m.run(&["con", "down", "Two"]).unwrap();
    assert!(m.run(&query).is_err());
    assert!(
        m.run(&["dns", "statistics"])
            .unwrap()
            .contains("Cache entries: 0")
    );
    println!(
        "DNS: two lookups, one upstream request. Flush, profile isolation, UDP, TCP and disconnect passed."
    );
}
