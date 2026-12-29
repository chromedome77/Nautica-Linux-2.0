use std::process::{Command,Stdio};
pub type Result<T>=std::result::Result<T,&'static str>;
pub const PAC:&str="/usr/bin/pacman";
pub const LOCAL:&str="/var/lib/pacman/local";
pub fn token(x:&str)->bool{
    !x.is_empty() && x.len()<=180 && !x.starts_with(['-','.']) && x.bytes().all(|b|b.is_ascii_alphanumeric() || b"+_.@-:~".contains(&b))
}
pub fn command(program:&str)->Command{
    let mut cmd=Command::new(program);cmd.env_clear().env("LC_ALL","C").env("PATH","/usr/bin").stdin(Stdio::null());cmd
}
pub fn query(program:&str,args:&[&str])->Result<String>{
    let out=command(program).args(args).output().map_err(|_|"Package tool unavailable")?;
    if !out.status.success() || out.stdout.len()>32<<20 || (program==PAC && out.stderr.split(|x|*x==10).any(|l|l.starts_with(b"error:"))){return Err("Package query failed")}
    String::from_utf8(out.stdout).map_err(|_|"Package metadata encoding failed")
}
pub fn digest(x:&str)->bool{x.len()==64 && x.bytes().all(|b|b.is_ascii_hexdigit())}
pub fn protected(name:&str,files:&str)->bool{
    matches!(name,"base"|"base-devel"|"grub"|"systemd"|"pacman"|"linux"|"linux-lts"|"networkmanager"|"bash"|"sudo"|"openssh"|"polkit"|"glibc"|"mkinitcpio"|"dracut"|"archlinux-keyring") ||
    name.starts_with("pacific-") || name.starts_with("nautica-") ||
    files.lines().any(|path|["boot/","efi/","usr/lib/modules/","usr/lib/firmware/","usr/lib/systemd/","usr/share/libalpm/hooks/","etc/","usr/lib/initcpio/","usr/lib/NetworkManager/"].iter().any(|root|path.starts_with(root)))
}

pub const MARK:&str="# Package Monitor disabled ";
pub fn marked(line:&str)->Option<(&str,&str)>{
    let (repo,text)=line.strip_prefix(MARK)?.split_once(" | ")?;
    (token(repo) && repo!="options").then_some((repo,text))
}
