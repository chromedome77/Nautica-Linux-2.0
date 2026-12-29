use serde_json::{Value,json};
use std::{collections::{HashMap,HashSet},env,ffi::CString,fs,io::{BufRead,BufReader,Write},os::unix::fs::{DirBuilderExt,PermissionsExt},path::{Path,PathBuf},process::{Command,Stdio},thread,time::{SystemTime,UNIX_EPOCH}};
use base64::prelude::*;
mod common;
mod width;
use common::*;
mod store;
mod config;
mod approval;
mod research;
mod dependencies;
mod inspect;
mod impact;
mod advisor;
mod local;
const MIRROR:&str="https://fastly.mirror.pkgbuild.com";
const FMT:&str="%n\t%v\t%r\t%f\t%h\t%s\t%a\t%e\t%D\t%p\t%g\t%M\t%C\t%P\t%d";
unsafe extern "C" {
    fn alpm_pkg_vercmp(a:*const i8,b:*const i8)->i32;
    fn inspect_archive(path:*const i8,n:*const i8,v:*const i8,arch:*const i8)->i32;
    fn umask(mask:u32)->u32;
}
fn c(x:&str)->CString{CString::new(x).expect("NUL in input")}
fn cmp(a:&str,b:&str)->i32{unsafe{alpm_pkg_vercmp(c(a).as_ptr(),c(b).as_ptr())}}
fn s<'a>(obj:&'a Value,key:&str)->&'a str{obj[key].as_str().unwrap_or("")}
fn now()->u64{SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs()}
fn clean(x:&str)->String{x.chars().filter(|ch|!ch.is_control() && !matches!(*ch,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')).take(300).collect()}
fn flag(p:&mut Value,level:i32,msg:&str){
    p["level"]=json!(p["level"].as_i64().unwrap_or(0).max(level as i64));
    let list=p["reasons"].as_array_mut().unwrap();
    if !list.iter().any(|x|x==msg){list.push(json!(msg))}
}
fn stable(repo:&str)->bool{matches!(repo,"core"|"extra"|"multilib")}
fn host(raw:&str)->String{
    let Some((scheme,rest))=raw.split_once("://") else{return "Unknown".into()};
    if scheme=="file"{return "Local mirror".into()}
    let domain=rest.split(['/', '?','#']).next().unwrap_or("").rsplit('@').next().unwrap_or("");
    if !matches!(scheme,"https"|"http") || !token(domain){return "Unknown".into()}
    format!("{scheme}://{}",domain.to_ascii_lowercase())
}
fn toolchain()->bool{Path::new("/usr/bin/makepkg").is_file() && Path::new("/usr/bin/git").is_file()}
struct Repo{source:String,strict:bool}
fn sources()->Result<HashMap<String,Repo>>{
    let conf="/usr/bin/pacman-conf";
    query(conf,&["--repo-list"])?.lines().map(|repo|{
        if !token(repo){return Err("Unexpected repository name")}
        let servers=query(conf,&["-r",repo,"Server"])?;
        let mut policy=query(conf,&["-r",repo,"SigLevel"])?; if policy.trim().is_empty(){policy=query(conf,&["SigLevel"])?}
        let strict=["PackageRequired","PackageTrustedOnly"].iter().all(|req|policy.lines().any(|v|v==*req));
        Ok((repo.to_string(),Repo{source:host(servers.lines().next().unwrap_or("")),strict}))
    }).collect()
}
struct Meta{version:String,repo:String,file:String,sha:String,size:u64,arch:String,base:String,deps:Vec<String>,provides:Vec<String>,needs:Vec<String>,packager:String,sig:String,desc:String}
fn parse(raw:&str)->Result<HashMap<String,Meta>>{
    let mut items=HashMap::new();
    for line in raw.lines(){
        let cols:Vec<_>=line.splitn(15,'\t').collect();
        let [name,version,repo,file,sha,size,arch,base,deps,packager,sig,make,check,provides,desc]=cols[..] else{return Err("Incomplete transaction data")};
        if ![name,version,repo,file,arch].into_iter().all(token) || items.contains_key(name){return Err("Invalid transaction metadata")}
        items.insert(name.to_string(),Meta{version:version.into(),repo:repo.into(),file:file.into(),sha:sha.into(),size:size.parse().map_err(|_|"Bad size")?,arch:arch.into(),base:if token(base){base}else{name}.into(),deps:deps.split_whitespace().map(str::to_owned).collect(),provides:provides.split_whitespace().map(str::to_owned).collect(),needs:[make,check].into_iter().flat_map(str::split_whitespace).map(str::to_owned).collect(),packager:author(packager),sig:sig.into(),desc:clean(desc)});
    }
    Ok(items)
}
fn author(p:&str)->String{clean(p.split('<').next().unwrap_or("").trim())}
fn dep(p:&str)->String{p.split(['<','>','=']).next().unwrap_or("").into()}
fn secure_origin(p:&mut Value,repos:&HashMap<String,Repo>){
    let repo=s(p,"repo");
    if let Some(r)=repos.get(repo){
        if !stable(repo){flag(p,1,"Outside the stable Arch repositories. Review its origin.")}
        if !r.strict{flag(p,2,"Repository policy does not require trusted package signatures.")}
        if !r.source.starts_with("https://"){flag(p,1,"The preferred mirror does not use HTTPS.")}
    }else{flag(p,1,"No configured repository offers this package. Check its original build or supplier.")}
}
fn record(name:&str,scope:&str,v:&str,base:&str,desc:&str,author:&str,m:Option<&Meta>,repos:&HashMap<String,Repo>)->Value{
    let repo=m.map(|m|m.repo.as_str()).unwrap_or("Local");
    let source=repos.get(repo).map(|r|r.source.as_str()).unwrap_or("");
    let digest=m.filter(|m|m.version==v && digest(&m.sha)).map(|m|m.sha.as_str()).unwrap_or("");
    let mut p=json!({"scope":scope,"name":name,"version":v,"before":"","base":base,"desc":desc,"packager":author,"repo":repo,"source":source,"digest":digest,
        "change":"","level":0,"reasons":[],"alerts":[],"users":[],"history":[],"bytes":0,"archive":"","files":"","signature":"","build":stable(repo) && m.is_some_and(|m|m.version==v),"missing":[],"news":[]});
    p["needs"]=json!(m.filter(|m|m.version==v).map(|m|&m.needs));
    p["runtime"]=json!(m.filter(|m|m.version==v).map(|m|&m.deps));
    secure_origin(&mut p,repos);
    p
}
fn installed(repos:&HashMap<String,Repo>)->Result<Vec<Value>>{
    let official=query(PAC,&["-Qqn"])?;
    let mut args=vec!["-Sddp","--print-format",FMT,"--"];
    args.extend(official.lines());
    let meta=if args.len()>4{parse(&query(PAC,&args)?)?}else{HashMap::new()};
    let mut rows=vec![];
    let home=PathBuf::from(env::var_os("HOME").unwrap());
    let identity=fs::read_to_string(home.join(".config/nautica-package-monitor/repackager")).unwrap_or_default();
    let info=query(PAC,&["-Qi"])?;let usage=dependencies::usage(&info)?;
    for line in query(PAC,&["-Q"])?.lines(){
        let (name,v)=line.split_once(' ').ok_or("Invalid installed record")?;
        if !token(name)|| !token(v){return Err("Unusual installed package name or version")}
        let path=Path::new(LOCAL).join(format!("{name}-{v}/desc"));
        let text=fs::read_to_string(&path).map_err(|_|"The installed database changed. Check again.")?;
        let fields:HashMap<_,_>=text.split("\n\n").filter_map(|x|x.split_once('\n')).collect();
        let val=|key:&str|fields.get(key).copied().unwrap_or("");
        let base=val("%BASE%");
        let mut p=record(name,"Installed",v,if token(base){base}else{name},&clean(val("%DESC%")),&author(val("%PACKAGER%")),meta.get(name),repos);
        let u=usage.get(name).ok_or("Cannot resolve installed dependents")?;
        p["role"]=json!(u.role);p["users"]=json!(u.required);p["optionalUsers"]=json!(u.optional);
        p["runtime"]=json!(val("%DEPENDS%").lines().collect::<Vec<_>>());
        p["arch"]=json!(clean(val("%ARCH%")));
        let signed=val("%VALIDATION%").lines().any(|t|t=="pgp");
        p["signature"]=json!(if signed{"PGP recorded at install"}else{"No PGP validation recorded"});
        if !signed && stable(s(&p,"repo")){flag(&mut p,1,"Local records do not show signature validation at install.")}
        local::assess(&mut p,&home,path.parent().unwrap(),val("%ARCH%"),val("%PACKAGER%"),identity.trim());
        p["files"]=json!("Not checked yet");
        if let Some(m)=meta.get(name){if cmp(v,&m.version)>0{flag(&mut p,1,"Installed version is newer than the local repository index.")}}
        rows.push(p);
    }
    if rows.is_empty(){return Err("Installed package list is empty")}
    Ok(rows)
}

fn file_checks()->Result<(HashMap<String,(u32,u32,String)>,usize)>{
    let mut child=command(PAC).arg("-Qkk").stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().map_err(|_|"File check unavailable")?;
    let stdout=child.stdout.take().unwrap();
    let counted=thread::spawn(move||BufReader::new(stdout).lines().map_while(|l|l.ok()).filter(|l|l.contains(" total files, ")).count());
    let mut flags=HashMap::new();
    for line in BufReader::new(child.stderr.take().unwrap()).lines().map_while(|l|l.ok()){
        let Some((pkg,detail))=line.strip_prefix("warning: ").and_then(|l|l.split_once(": ")) else{continue};
        let missing=detail.ends_with("(No such file or directory)");
        let changed=["(SHA256 checksum mismatch)","(File type mismatch)","(Symlink path mismatch)"].iter().any(|t|detail.ends_with(t));
        let unavailable=detail.contains("Permission denied") || detail.contains("failed to calculate") || detail.contains("mtree");
        if !changed && !unavailable && !missing{continue}
        let entry=flags.entry(pkg.to_string()).or_insert((0,0,String::new()));
        if changed || missing{
            entry.0+=1;
            if entry.2.is_empty(){entry.2=clean(detail)}
        }else{entry.1+=1}
    }
    let n=counted.join().map_err(|_|"File check interrupted")?;
    if !matches!(child.wait().ok().and_then(|s|s.code()),Some(0|1)){return Err("File check interrupted")}
    Ok((flags,n))
}

fn signature(path:&Path,m:&Meta,name:&str,p:&mut Value)->(&'static str,i32){
    let Some(path)=path.to_str()else{return ("Unreadable archive",1)};
    let Ok(sum)=query("/usr/bin/sha256sum",&[path]) else{return ("Cannot read archive",1)};
    if sum.split_whitespace().next()!=Some(&m.sha){return ("SHA-256 mismatch",2)}
    let Ok(sig)=BASE64_STANDARD.decode(&m.sig)else{return ("Invalid signature metadata",2)};
    let Ok(mut gpg)=command("/usr/bin/gpg").args(["--batch","--no-options","--lock-never","--no-auto-check-trustdb","--no-auto-key-retrieve","--homedir","/etc/pacman.d/gnupg","--status-fd","1","--verify","-",path])
        .stdin(Stdio::piped()).stderr(Stdio::null()).stdout(Stdio::piped()).spawn() else{return ("GnuPG unavailable",1)};
    let wrote=gpg.stdin.take().unwrap().write_all(&sig).is_ok();
    let Ok(output)=gpg.wait_with_output()else{return ("Signature check unavailable",1)};
    let status=String::from_utf8_lossy(&output.stdout);
    let has=|tag:&str|status.lines().any(|l|l.split_whitespace().nth(1)==Some(tag));
    if !wrote || !output.status.success() || !has("VALIDSIG") || !(has("TRUST_FULLY") || has("TRUST_ULTIMATE")) ||
       ["BADSIG","EXPSIG","REVKEYSIG","EXPKEYSIG","ERRSIG"].iter().any(|t|has(t)){return ("Signature invalid or untrusted",2)}
    let verified=unsafe{inspect_archive(c(path).as_ptr(),c(name).as_ptr(),c(&m.version).as_ptr(),c(&m.arch).as_ptr())};
    if verified!=1{return ("Archive identity not verified",2)}
    width::archive(p,path);
    inspect::details(p,path,&status);
    ("SHA-256, trusted signature and identity match",0)
}
fn candidates(items:&HashMap<String,Meta>,local:&HashMap<String,String>,repos:&HashMap<String,Repo>,verify:Option<&Path>)->Vec<Value>{
    let mut out=vec![];
    for (name,m) in items{
        let mut row=record(name,"Pending",&m.version,&m.base,&m.desc,&m.packager,Some(m),repos);
        row["bytes"]=json!(m.size);row["arch"]=json!(m.arch);row["runtime"]=json!(m.deps);
        if let Some(old)=local.get(name){
            row["before"]=json!(old);
            if cmp(&m.version,old)<0{flag(&mut row,2,"Planned downgrade. Verify the repository and rollback.")}
        }else{
            let mut requested:Vec<_>=items.iter().filter(|(_,p)|p.deps.iter().any(|d|dependencies::provider(d,items)==Some(name.as_str()))).map(|(n,_)|n.clone()).collect();
            requested.sort();
            let why=if requested.is_empty(){"New package. Check why it was added.".into()}else{format!("New dependency requested by {}.",requested.join(", "))};
            flag(&mut row,1,&why);
            row["users"]=json!(requested);
        }
        let cache=Path::new("/var/cache/pacman/pkg").join(&m.file);
        let (message,level)=if !digest(&m.sha){("Missing SHA-256",2)}
            else if m.sig.is_empty() || m.sig.len()>32768 || BASE64_STANDARD.decode(&m.sig).is_err(){("Missing or malformed signature",2)}
            else if cache.symlink_metadata().is_ok_and(|f|f.is_file()){signature(&cache,m,name,&mut row)}
            else if let Some(dir)=verify{research::verify(dir,m,name,&mut row)}
            else{("Not cached. Archive not verified",0)};
        row["archive"]=json!(message);
        if level>0{flag(&mut row,level,message)}
        row["signature"]=json!(if level==0 && message.starts_with("SHA-256"){"Verified against pacman keyring"}else if level>0{"Unverified"}else{"Signature listed in repository"});
        out.push(row);
    }
    out
}
fn scan(dir:&Path,full:bool,verify:bool)->Result<Value>{
    let stamp=||fs::metadata(LOCAL).ok().and_then(|f|f.modified().ok());
    let start=stamp();
    let repos=sources()?;
    let mut local=installed(&repos)?;
    let versions:HashMap<_,_>=local.iter().map(|p|(s(p,"name").to_owned(),s(p,"version").to_owned())).collect();
    let dry=query(PAC,&["-Sup","--print-format",FMT]).and_then(|raw|parse(&raw));
    let (feeds,fresh,checks,directory)=thread::scope(|scope|{
        if !full{return (None,None,None,None)}
        let directory=scope.spawn(research::mirror_directory);
        let feeds=scope.spawn(research::Feeds::load);
        let db=scope.spawn(||research::mirror(dir,&repos));
        let files=file_checks().ok();
        (feeds.join().ok(),db.join().ok().flatten(),files,directory.join().ok().flatten())
    });
    if stamp()!=start{return Err("Packages changed during the check. Run it again.")}
    let local_plan=dry.as_ref().ok();
    let (plan,source)=if let Some(remote)=&fresh{(Some(remote),"Arch mirror")}else{(local_plan,"Local index")};
    let permit=verify && fresh.as_ref().is_some_and(|items|items.values().try_fold(0u64,|n,m|n.checked_add(m.size)).is_some_and(|n|n<=256<<20));
    let mut rows=plan.map(|items|candidates(items,&versions,&repos,permit.then_some(dir))).unwrap_or_default();
    if permit{inspect::recipes(&mut rows)}
    for p in &mut rows{
        if verify && !permit && s(p,"archive").starts_with("Not cached"){p["archive"]=json!("Skipped. Fresh index required and plan must be ≤ 256 MiB.");}
        if let Some(old)=local_plan.and_then(|items|items.get(s(p,"name"))){
            if fresh.is_some() && old.version==s(p,"version") && digest(&old.sha) && old.sha!=s(p,"digest"){
                flag(p,2,"Local and fresh indexes disagree on the SHA-256 for this version.")
            }
        }
        let name=s(p,"name");
        if let Some(before)=local.iter().find(|l|s(l,"name")==name){
            if before["localSigner"].is_string(){flag(p,1,"This update replaces a locally signed repack. Review local changes first.")}
            for key in ["users","optionalUsers","role"]{p[key]=before[key].clone()}
            if p["packager"]!=before["packager"]{flag(p,1,&format!("Different packager for this build. Previously {}. Now {}. Check the signer in Security.",s(before,"packager"),s(p,"packager")))}
            if p["base"]!=before["base"]{flag(p,1,"The source package changed since installation.")}
        }
    }
    let complete=checks.as_ref().is_some_and(|(_,n)|*n==local.len());
    for p in &mut local{
        if full{
            let db=Path::new(LOCAL).join(format!("{}-{}",s(p,"name"),s(p,"version")));
            width::installed(p,&db.join("files"));
        }
        width::assess(p,None);
        if let Some((flags,_))=&checks{
            if let Some((changed,unreadable,path))=flags.get(s(p,"name")){
                p["files"]=json!(format!("{changed} differences · {unreadable} unreadable"));
                if *changed>0{flag(p,if path.starts_with("/usr/bin/") || path.starts_with("/usr/lib/"){2}else{1},path)}
            }else if complete{p["files"]=json!("No tracked differences reported")}
            else{p["files"]=json!("Check incomplete")}
        }
    }
    for p in &mut rows{
        let prior=local.iter().find(|v|v["name"]==p["name"]);
        width::assess(p,prior);
    }
    rows.extend(local);
    for p in &mut rows {
        if let Some(ref f)=feeds{f.assess(p)}
    }
    dependencies::assess(&mut rows,plan);
    for mut row in config::inspect(&repos,Path::new(&env::var_os("HOME").unwrap())){
        if full{research::compare_mirrors(&mut row,directory.as_ref())}
        rows.push(row)
    }
    if stamp()!=start{return Err("Packages changed during the check. Run it again.")}
    let build=toolchain() && versions.contains_key("base-devel");
    let lock=Path::new("/var/lib/pacman/db.lck").exists();
    let cleanup_checked=complete && !lock && fresh.is_some() && feeds.as_ref().is_some_and(|f|f.status()["arch"]==true && !s(&f.status(),"kev").is_empty());
    if let Some(plan)=fresh.as_ref().filter(|_|cleanup_checked){dependencies::cleanup(&mut rows,plan)}
    if stamp()!=start{return Err("Packages changed during the check. Run it again.")}
    let status=feeds.map(|f|f.status()).unwrap_or(json!({"arch":false,"kev":"","news":[]}));
    Ok(json!({"processes":width::processes(false).ok(),"at":now(),"rows":rows,"source":source,"lock":lock,"plan":plan.is_some(),"feeds":status,"tools":build,"reproTool":Path::new("/usr/bin/makerepropkg").is_file(),"files":complete,"full":full,"cleanupChecked":cleanup_checked}))
}
fn run()->Result<()>{
    unsafe{umask(0o077);}
    let arg=env::args().nth(1).unwrap_or_default();
    if arg=="--processes"{println!("{}",width::processes(true)?);return Ok(())}
    if arg=="--impact"{
        let args:Vec<_>=env::args().skip(2).collect();
        if args.len()!=2{return Err("Expected one installed package and version")}
        println!("{}",impact::preview(&args[0],&args[1])?);return Ok(())
    }
    let dir=PathBuf::from(env::var_os("HOME").ok_or("No home folder")?).join(".local/state/nautica-package-monitor");
    fs::DirBuilder::new().recursive(true).mode(0o700).create(&dir).map_err(|_|"Cannot create private folder")?;
    if !dir.symlink_metadata().is_ok_and(|d|d.is_dir() && d.permissions().mode()&0o077==0){return Err("The history folder must be private")}
    let db=store::Store::open(&dir.join("history.sqlite3"))?;
    let report=match arg.as_str(){
        "--ask"=>{let mut old=db.read(false)?;if old.is_null(){old=scan(&dir,false,false)?}advisor::ask(&old)?},
        "--preflight"=>return approval::preflight(&db,&dir,env::args().nth(2).and_then(|v|v.parse().ok()).ok_or("Missing report date")?),
        "--show"=>{let old=db.read(false)?;if old.is_null(){scan(&dir,false,false)?}else{old}},
        "--scan"|"--weekly"|"--verify"=>{
            let lock=fs::OpenOptions::new().create(true).truncate(false).write(true).open(dir.join("scan.lock")).map_err(|_|"Cannot start a check")?;
            lock.try_lock().map_err(|_|"A check is already running. Reopen the report shortly.")?;
            let mut report=scan(&dir,true,arg=="--verify")?;
            db.commit(&mut report)?;
            report
        }
        _=>return Err("Expected --show, --scan or --weekly")
    };
    if arg=="--weekly"{
        let rows=report["rows"].as_array().unwrap();
        let review=rows.iter().filter(|r|r["level"]!=0).count();
        let _=Command::new("/usr/bin/notify-send").args(["-a","Package Monitor","Package review finished",&format!("{review} items need review. Open Package Monitor for findings and coverage.")]).status();
    }else{println!("{report}")}
    Ok(())
}
fn main(){if let Err(e)=run(){eprintln!("{e}");std::process::exit(1)}}

#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn redact_and_reject(){
        assert_eq!(host("https://x:y@example.test/p?foo"),"https://example.test");
        assert_eq!(host("file:///tmp/dir"),"Local mirror");
        assert!(parse("broken").is_err());assert!(!token("../test"));
        assert!(cmp("2:1.0-1","1:2.0-3")>0);
    }
    #[test]fn inherited_signature_policy(){
        let repos=sources().unwrap();
        let policy=query("/usr/bin/pacman-conf",&["SigLevel"]).unwrap();
        for (name,r) in repos{
            if query("/usr/bin/pacman-conf",&["-r",&name,"SigLevel"]).unwrap().trim().is_empty(){
                assert_eq!(r.strict,policy.contains("PackageRequired") && policy.contains("PackageTrustedOnly"));
            }
        }
    }
}
