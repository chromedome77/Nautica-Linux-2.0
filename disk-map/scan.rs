use serde_json::{json, Value};
use std::{collections::HashSet, env, fs, io, os::unix::{fs::{MetadataExt,OpenOptionsExt},io::AsRawFd},path::{Path,PathBuf},time::{UNIX_EPOCH,SystemTime}};

const HELP:&str="Disk Map 1.0.0   ·   Read-only allocated space by folder

  diskmap [OPTIONS] [--] [FOLDER]    Defaults to ~/Projects, then home
  --outside             Exclude NauticaOS and its linked Desktop, Native and Setup
  --images              List disk image candidates recursively, oldest first
  --older DAYS          Modified at least DAYS ago
  --days DAYS           Modified within the last DAYS
  --sort KEY            size, oldest, recent or name
  --limit N             Show the first N results (20 by default, 0 for all)
  --json                Machine-readable results, all rows by default

  diskmap --outside
  diskmap --images --older 7 ~
  diskmap --days 7 --sort oldest ~/Projects

Folders use their newest observed modification. A date cannot prove disuse.
Links are not followed. Hard links count once. Shared extents can overlap.";
const TYPES:[&str;6]=["VM disks","Raw images","Volumes","Packages","Programs","Other"];
fn kind(path:&Path,m:&fs::Metadata)->usize{
    if !m.is_file(){return 5}
    let ext=path.extension().unwrap_or_default().to_string_lossy().to_ascii_lowercase();
    match ext.as_str() {
        "qcow"|"qcow2"|"qed"|"vdi"|"vmdk"|"vhd"|"vhdx"|"vpc"|"hdd"|"cow"=>0,
        "raw"|"img" if m.size()>=16*1024*1024=>1,
        "nvol"=>2,
        "zst"|"xz"|"tar"|"gz"|"zip"|"deb"|"rpm"|"dmg"|"iso"|"7z"|"bz2"|"tgz"=>3,
        "a"|"o"|"so"|"rlib"|"dylib"|"dll"|"exe"=>4,
        _ if m.mode()&0o111!=0=>4,
        _=>5
    }
}
#[derive(Default)]
struct Row{
    name:String, dir:bool,link:bool,mtime:i64, files:u64, gaps:usize, sizes:[u64;6]
}
impl Row{
    fn bytes(&self)->u64{ self.sizes.iter().sum() }
    fn json(&self)->Value{json!({"name":self.name,"dir":self.dir,"link":self.link,"mtime":self.mtime,
        "bytes":self.bytes(),"files":self.files,"gaps":self.gaps,"sizes":self.sizes})}
}
#[derive(Default)]
struct Scan{
    dev:u64, seen:HashSet<(u64,u64)>, protected:Vec<PathBuf>, errors:Vec<String>, skipped:usize,
    images:Vec<Row>, want_images:bool
}
fn directory(p:&Path)->io::Result<fs::File>{
    fs::OpenOptions::new().read(true).custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW).open(p)
}
fn children(fd:&fs::File)->io::Result<fs::ReadDir>{
    fs::read_dir(format!("/proc/self/fd/{}",fd.as_raw_fd()))
}
impl Scan{
    fn gap(&mut self,r:&mut Row,p:&Path,why:impl std::fmt::Display){
        r.gaps+=1;
        self.skipped+=1;
        if self.errors.len()<64{self.errors.push(format!("{} · {why}",p.display()))}
    }
    fn walk(&mut self,path:&Path,relative:&Path,r:&mut Row,exclude:bool,depth:usize){
        if !exclude && self.protected.iter().any(|p|p==relative){return}
        let m=match fs::symlink_metadata(path){Ok(m)=>m,Err(e)=>return self.gap(r,relative,e)};
        if m.dev()!=self.dev{return self.gap(r,relative,"another filesystem")}
        if (m.is_dir() || m.nlink()>1) && !self.seen.insert((m.dev(),m.ino())){return}
        if depth==0{r.dir=m.is_dir();r.link=m.is_symlink()}
        if !exclude {
            let k=kind(relative,&m);
            let b=m.blocks()*512;
            r.mtime=r.mtime.max(m.mtime());
            r.sizes[k]+=b;
            if m.is_file(){
                r.files+=1;
                if k<2 && self.want_images{
                    let mut img=Row{name:relative.to_string_lossy().into_owned(),mtime:m.mtime(),files:1,..Row::default()};
                    img.sizes[k]=b;
                    self.images.push(img)
                }
            }
        }
        if !m.is_dir(){return}
        if depth>256{return self.gap(r,relative,"depth limit")}
        // Walk through pinned directories, never through a substituted symbolic link.
        let fd=match directory(path){Ok(f)=>f,Err(e)=>return self.gap(r,relative,e)};
        if !fd.metadata().is_ok_and(|s|s.dev()==m.dev() && s.ino()==m.ino()){
            return self.gap(r,relative,"directory changed")
        }
        let it=match children(&fd){Ok(v)=>v,Err(e)=>return self.gap(r,relative,e)};
        for e in it{
            match e{
                Ok(e)=>self.walk(&e.path(),&relative.join(e.file_name()),r,exclude,depth+1),
                Err(e)=>self.gap(r,relative,e)
            }
        }
    }
    fn outside(&mut self,root:&Path)->io::Result<()>{
        let os=root.join("NauticaOS");
        if !os.is_dir(){return Err(io::Error::other("--outside requires a folder containing NauticaOS"))}
        self.protected.push(PathBuf::from("NauticaOS"));
        for name in ["Desktop","Native","Setup"]{
            let p=os.join(name);
            match p.canonicalize(){
                Ok(target)=>{
                    if let Ok(rel)=target.strip_prefix(root){
                        if !rel.as_os_str().is_empty() && !rel.starts_with("NauticaOS"){self.protected.push(rel.into())}
                    }
                },
                Err(e) if e.kind()==io::ErrorKind::NotFound && !p.is_symlink()=>{},
                Err(e)=>self.gap(&mut Row::default(),&p,e)
            }
        }
        // Give shared inodes to the protected copy before visiting the rest.
        for p in self.protected.clone(){ self.walk(&root.join(&p),&p,&mut Row::default(),true,0) }
        Ok(())
    }
}
fn clean(s:&str)->String{
    s.chars().map(|c|if c.is_control() || matches!(c,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}'){'�'}else{c}).collect()
}
fn size(n:u64)->String{
    let mut b=n as f64;
    for unit in ["B","KiB","MiB","GiB","TiB","PiB"]{
        if b<1024.0{return if unit=="B"{format!("{n} B")}else{format!("{b:.2} {unit}")}}
        b/=1024.0
    }
    format!("{b:.1} EiB")
}
fn age(n:i64)->String{match n{
    ..0=>"future".into(), 0..60=>"now".into(),60..3600=>format!("{}m",n/60),
    3600..86400=>format!("{}h",n/3600),_=>format!("{}d",n/86400)
}}
fn run()->Result<(),Box<dyn std::error::Error>>{
    let mut args=env::args_os().skip(1);
    let (mut outside,mut images,mut machine,mut catalog)=(false,false,false,false);
    let (mut path,mut limit,mut sort,mut older,mut days)=(None,None,None,None,None);
    let mut within=PathBuf::new();
    let mut flags=true;
    while let Some(a)=args.next(){
        let mut value=||args.next().ok_or("missing option value");
        let number=|v:std::ffi::OsString|->Result<u32,_>{v.to_string_lossy().parse().map_err(|_|"expected a nonnegative integer")};
        match if flags {a.to_str().unwrap_or("")}else{""}{
            "--"=>flags=false,"--help"|"-h"=>{println!("{HELP}");return Ok(())},
            "--version"=>{println!("Disk Map {} (1)",env!("CARGO_PKG_VERSION"));return Ok(())},
            "--outside"=>outside=true,"--images"=>images=true,"--json"=>machine=true,"--catalog"=>catalog=true,
            "--limit"=>limit=Some(number(value()?)? as usize),
            "--sort"=>sort=Some(value()?.to_string_lossy().into_owned()),
            "--older"=>older=Some(i64::from(number(value()?)?)*86400),
            "--days"=>days=Some(i64::from(number(value()?)?)*86400),
            "--within"=>within=PathBuf::from(value()?),
            v if v.starts_with('-')=>return Err(format!("unknown option {v}").into()),
            _=>if path.replace(PathBuf::from(a)).is_some(){return Err("choose one folder".into())}
        }
    }
    let sort=sort.as_deref().unwrap_or(if images{"oldest"}else{"size"});
    if !matches!(sort,"size"|"oldest"|"recent"|"name"){return Err("invalid sort key".into())}
    if !within.components().all(|c|matches!(c,std::path::Component::Normal(_))){return Err("invalid subfolder".into())}
    let root=path.unwrap_or_else(||{
        let home=PathBuf::from(env::var_os("HOME").unwrap_or_else(||".".into()));
        let p=home.join("Projects"); if p.is_dir(){p}else{home}
    }).canonicalize()?;
    let mut fd=directory(&root)?;
    let mut scan=Scan{dev:fd.metadata()?.dev(),want_images:images||catalog,..Scan::default()};
    if outside{scan.outside(&root)?}
    if scan.protected.iter().any(|p|within.starts_with(p)){return Err("protected location".into())}
    for part in within.iter(){
        fd=directory(&PathBuf::from(format!("/proc/self/fd/{}",fd.as_raw_fd())).join(part))?;
        if fd.metadata()?.dev()!=scan.dev{return Err("another filesystem".into())}
    }
    let mut entries=children(&fd)?.collect::<io::Result<Vec<_>>>()?;
    entries.sort_by_key(|e|e.file_name());
    let mut rows=vec![];
    for e in entries{
        let name=e.file_name();
        let rel=within.join(&name);
        if scan.protected.contains(&rel){continue}
        let mut r=Row{name:name.to_string_lossy().into_owned(),..Row::default()};
        scan.walk(&e.path(),&rel,&mut r,false,0);
        if r.mtime!=0 || r.files>0 || r.gaps>0 || r.dir || r.link {rows.push(r)}
    }
    if images{rows=std::mem::take(&mut scan.images)}
    let now=SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs() as i64;
    rows.retain(|r|(r.mtime!=0 || (older.is_none() && days.is_none()))&&older.is_none_or(|v|now-r.mtime>=v)&&days.is_none_or(|v|now-r.mtime<v));
    rows.sort_unstable_by(|a,b|match sort{
        "oldest"=>a.mtime.cmp(&b.mtime),"recent"=>b.mtime.cmp(&a.mtime),"size"=>b.bytes().cmp(&a.bytes()),
        _=>a.name.cmp(&b.name)
    }.then_with(||a.name.cmp(&b.name)));
    let mut sizes=[0u64;6];
    for r in &rows{for (i,b) in r.sizes.iter().enumerate(){sizes[i]+=b}}
    let bytes:u64=sizes.iter().sum();
    let files:u64=rows.iter().map(|r|r.files).sum();
    let count=rows.len();
    let n=limit.unwrap_or(if machine{0}else{20});
    if n>0{rows.truncate(n)}
    let base=if within.as_os_str().is_empty(){root}else{root.join(&within)};
    if machine{
        let list=|v:&[Row]|v.iter().map(Row::json).collect::<Vec<_>>();
        let obj=json!({"root":base.to_string_lossy(),"now":now,"count":count,"bytes":bytes,"files":files,
            "types":TYPES,"sizes":sizes,"rows":list(&rows),"images":list(&scan.images),"skipped":scan.skipped,
            "errors":scan.errors,"excluded":scan.protected.iter().map(|p|p.to_string_lossy()).collect::<Vec<_>>()});
        serde_json::to_writer(io::stdout().lock(),&obj)?;
        return Ok(())
    }
    println!("\n  DISK MAP    {}{}\n  {} allocated   ·   {files} files   ·   {count} results{}",
        clean(&base.display().to_string()),if outside{"    /    Outside Nautica"}else{""},size(bytes),if scan.skipped>0{"   ·   partial"}else{""});
    println!("  {}\n",TYPES.iter().zip(sizes).filter(|(_,b)|*b>0).map(|(t,b)|format!("{t} {}",size(b))).collect::<Vec<_>>().join("   "));
    println!("  {:>11}  {:>6}   {:12}   {}","ON DISK","AGE","SHARE",if images{"IMAGE"}else{"ITEM"});
    for r in &rows{
        let share=r.bytes() as f64/bytes.max(1) as f64;
        let bars=(share*12.0).ceil() as usize;
        println!("  {:>11}  {:>6}   {}{}   {}{}{}",size(r.bytes()),if r.mtime==0{"—".into()}else{age(now-r.mtime)},"━".repeat(bars),"·".repeat(12-bars),clean(&r.name),
            if r.dir{"/"}else if r.link{"@"}else{""},if r.gaps>0{"  [partial]"}else{""})
    }
    if count>rows.len(){println!("\n  Showing {} of {count}   ·   --limit 0 shows all",rows.len())}
    if scan.skipped>0{
        println!("\n  {} skipped   ·   first paths below, see --json for details",scan.skipped);
        for e in scan.errors.iter().take(3){println!("  {}",clean(e))}
    }
    if images{println!("\n  Modified age is not last use. Raw images may be installers. Check backing chains before cleanup.")}
    Ok(())
}
fn main(){
    if let Err(e)=run(){
        if e.downcast_ref::<io::Error>().is_some_and(|e|e.kind()==io::ErrorKind::BrokenPipe){return}
        eprintln!("diskmap: {}",clean(&e.to_string()));std::process::exit(1)
    }
}
