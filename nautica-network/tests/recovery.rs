use nautica_network::{Manager,Lab};
use std::{fs,process::Command};

fn main(){
    let host=fs::read_link("/proc/self/ns/net").unwrap();
    let mut session=Manager::new(Some(Lab::new().unwrap())).unwrap();
    assert_ne!(host,fs::read_link("/proc/self/ns/net").unwrap());
    let mut add=vec!["con","add","type","ethernet","ifname","lab0","ipv4.method","manual","con-name","Local","ipv4.addresses","192.0.2.8/24"];
    add.extend(["ipv6.addresses","2001:db8::8/64"]);
    session.run(&add).unwrap();
    session.run(&["con","up","Local"]).unwrap();
    add[9]="Routed";
    add[11]="198.51.100.7/24";
    add[13]="2001:db8::7/64";
    add.extend(["ipv4.gateway","198.51.100.1"]);
    session.run(&add).unwrap();

    // Occupy the requested metric on a second interface, after the first profile is active.
    for args in [&["link","set","lo","up"][..],&["route","add","default","dev","lo","metric","100"]]{
        assert!(Command::new("/usr/bin/ip").env_clear().args(args).status().unwrap().success())
    }
    let error=session.run(&["con","up","Routed"]).unwrap_err();
    assert!(error.contains("Previous configuration restored"),"{error}");
    let after=session.run(&["dev","show","lab0"]).unwrap();
    assert!(after.contains("192.0.2.8/24") && !after.contains("198.51.100.7"));
    assert!(after.contains("2001:db8::8/64") && !after.contains("2001:db8::7/64"));
    assert!(session.run(&["dns","query","link.nautica.test","AAAA"]).unwrap().contains("2001:db8::8"));
    assert!(session.run(&["ready"]).is_ok());
    assert!(session.run(&["-t","con","show"]).unwrap().contains("Local:ethernet:lab0"));
    assert!(session.run(&["dev","show","lo"]).unwrap().contains("IP4.METRIC"));
    println!("Route conflict rejected. Prior address restored and the other route preserved.")
}
