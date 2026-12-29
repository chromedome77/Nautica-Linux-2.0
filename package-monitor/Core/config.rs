use super::*;
use std::collections::BTreeSet;
use std::os::unix::fs::MetadataExt;
fn assess(p:&mut Value,raw:&str){
    for line in raw.lines(){
        let active=line.split('#').next().unwrap_or("").trim();
        let (k,v)=active.split_once('=').map(|(k,v)|(k.trim(),v.trim())).unwrap_or((active,""));
        match k {
            "SigLevel"|"RemoteFileSigLevel" if v.split_whitespace().any(|x|matches!(x,"PackageNever"|"Never"|"Optional"|"PackageOptional"|"PackageTrustAll"|"TrustAll"))=>flag(p,2,"Package signature checks are relaxed. Review the effective policy."),
            "LocalFileSigLevel" if v.contains("Never") || v.contains("TrustAll")=>flag(p,2,"Local package verification is disabled or accepts untrusted keys."),
            "IgnorePkg"|"IgnoreGroup"|"NoUpgrade"|"NoExtract"=>flag(p,1,"Update exclusions are configured. Check which packages or paths are held."),
            "XferCommand"=>flag(p,1,"A custom download command is configured."),
            "DisableSandbox"|"DisableSandboxFilesystem"|"DisableSandboxSyscalls"=>flag(p,1,"A download sandbox restriction has been disabled."),
            "Server"|"CacheServer" if !v.starts_with("https://")=>flag(p,1,"At least one source does not use HTTPS."),
            "INTEGRITY_CHECK" if !["sha256","sha384","sha512","b2"].iter().any(|x|v.contains(x))=>flag(p,1,"Review the default source checksum algorithm."),
            "Exec" if v.starts_with("/tmp/") || v.starts_with("/home/") || v.starts_with("/var/tmp/")=>flag(p,2,"A hook executes from a temporary or user folder."),
            "GPGDir"|"DBPath"|"RootDir"=>flag(p,1,"A custom package database, root or trust directory is configured."),
            _=>{}
        }
    }
}
pub(super) fn file_row(name:&str,path:&Path,kind:&str,notes:&str)->Value{
    let mut p=json!({"name":name,"scope":"Config","base":kind,"version":"File","desc":notes,"packager":"","repo":kind,"source":"","before":"","bytes":0,
        "digest":"","level":0,"reasons":[],"users":[],"news":[],"history":[],"change":"","signature":"","files":"","archive":"","build":false,"buildChecked":false,"missing":[],"alerts":[]});
    let Ok(meta)=path.symlink_metadata() else{flag(&mut p,1,"File is missing or cannot be read.");return p};
    if !meta.is_file() || meta.len()>4<<20{flag(&mut p,1,"Link, special file or oversized input. Review manually.");return p}
    let mode=meta.mode()&0o7777;
    if mode&0o022!=0 {flag(&mut p,2,"Group or other users can modify this file.")}
    if !name.starts_with('~') && !matches!(meta.uid(),0|65534){flag(&mut p,2,"Unexpected owner of a system file.")}
    p["version"]=json!(format!("Mode {mode:04o}"));
    p["files"]=json!(format!("Mode {mode:04o} · {} bytes",meta.len()));
    if let Ok(t)=query("/usr/bin/sha256sum",&[path.to_str().unwrap()]){
        p["digest"]=json!(t.split_whitespace().next().unwrap_or(""));
    }else{flag(&mut p,1,"Cannot calculate the file checksum.");}
    if kind!="Package tool"{
        match fs::read_to_string(path){Ok(text)=>assess(&mut p,&text),Err(_)=>flag(&mut p,1,"Cannot read configuration.")}
    }
    p
}
fn disabled(raw:&str)->BTreeSet<&str>{
    raw.lines().filter_map(marked).filter(|(repo,line)|line.split('#').next().unwrap().trim()==format!("[{repo}]")).map(|(repo,_)|repo).collect()
}
pub fn inspect(repos:&HashMap<String,Repo>,home:&Path)->Vec<Value>{
    let mut out=vec![];
    let mut files=BTreeSet::from(["/etc/pacman.conf".to_owned(),"/etc/makepkg.conf".into(),"/etc/pacman.d/mirrorlist".into()]);
    // Track explicit additional lists without ever following a path into a user's private files.
    let mut remaining=vec!["/etc/pacman.conf".to_string()];
    let mut uncovered=false;
    while let Some(path)=remaining.pop(){
        if files.len()>256{uncovered=true;break}
        if !fs::symlink_metadata(&path).is_ok_and(|m|m.is_file() && m.len() < 4<<20){uncovered=true;continue}
        if let Ok(text)=fs::read_to_string(&path){
            for line in text.lines(){
                if let Some((key,v))=line.split('#').next().unwrap_or("").split_once('='){
                    if key.trim()!="Include"{continue}
                    let path=v.trim();
                    if !path.strip_prefix("/etc/pacman.d/").is_some_and(token){uncovered=true;continue}
                    if files.insert(path.to_owned()){remaining.push(path.to_owned())}
                }
            }
        }
    }
    for (dir,suffix) in [("/etc/pacman.d/hooks",".hook"),("/usr/share/libalpm/hooks",".hook"),("/etc/makepkg.conf.d",".conf"),("/etc/pacman.d",".conf")]{
        if let Ok(entries)=fs::read_dir(dir){for entry in entries.flatten(){
            if let Some(n)=entry.file_name().to_str().filter(|v|token(v)&&v.ends_with(suffix)){files.insert(format!("{dir}/{n}"));}
        }}
    }
    for n in [".makepkg.conf",".config/pacman/makepkg.conf"]{
        if home.join(n).exists(){out.push(file_row(&format!("~/{n}"),&home.join(n),"Build settings","User overrides for makepkg. These settings can change the build environment."))}
    }
    for name in ["/usr/bin/pacman","/usr/bin/pacman-conf","/usr/bin/makepkg"]{
        out.push(file_row(name,Path::new(name),"Package tool","This program reads repository policy, builds packages or manages installations. Confirm changes against a trusted pacman release."));
    }
    for file in files{
        let (kind,note)=if file.ends_with(".hook"){("Transaction hook","This hook can run commands during package changes. Review the trigger and action if its contents change.")}
        else if file.contains("makepkg"){("Build settings","Controls build tools, compiler options and defaults for checking downloaded sources.")}
        else if file.ends_with("mirrorlist"){("Mirror list","The server order affects where packages are downloaded. A change can also be a routine mirror refresh.")}
        else{("Pacman settings","Controls package sources, download behavior and signature rules. Local file signatures may have a different policy.")};
        let mut row=file_row(&file,Path::new(&file),kind,note);
        if file=="/etc/pacman.conf" && uncovered{flag(&mut row,1,"An include path could not be fingerprinted. Inspect nested, external or wildcard includes.")}
        out.push(row);
    }
    if let Ok(raw)=fs::read_to_string("/etc/pacman.conf"){
        for repo in disabled(&raw){
            if repos.contains_key(repo){continue}
            let mut row=json!({"name":format!("[{repo}]"),"scope":"Config","base":"Repository","version":"Disabled","desc":"Package Monitor commented out this repository in /etc/pacman.conf. Packages available only here no longer get updates from it.","repo":repo,"source":"","packager":"","digest":"","level":0,"reasons":[],"users":[],"signature":"Disabled in pacman.conf","archive":"","files":"Updates disabled","build":false,"buildChecked":false,"missing":[],"news":[],"bytes":0,"before":"","change":"","history":[],"alerts":[]});
            if matches!(repo,"core"|"extra"){flag(&mut row,2,"Essential repository disabled. Re-enable it before upgrading.")}
            else{flag(&mut row,1,"Repository disabled. Review missed security updates.")}
            out.push(row)
        }
    }
    for (repo,r) in repos{
        let mut row=json!({"name":format!("[{repo}]"),"scope":"Config","base":"Repository","version":"Policy","desc":"Effective package policy and the first configured server. Actual download servers can differ after fallback.","repo":repo,"source":r.source,"packager":"","digest":"","level":0,"reasons":[],"users":[],"signature":if r.strict{"Trusted package signatures required"}else{"Review signature policy"},"archive":"","files":"","build":false,"buildChecked":false,"missing":[],"news":[],"bytes":0,"before":"","change":"","history":[],"alerts":[]});
        secure_origin(&mut row,repos);
        if let Ok(servers)=query("/usr/bin/pacman-conf",&["-r",repo,"Server"]){
            let all:Vec<_>=servers.lines().map(host).collect();
            let strict=all.iter().filter(|s|s.starts_with("https://")).count();
            row["files"]=json!(format!("{strict} of {} servers use HTTPS",all.len()));
            if strict!=all.len(){flag(&mut row,1,"Some fallback mirrors do not use HTTPS.")}
            row["users"]=json!(all);
        }
        out.push(row)
    }
    out
}
#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn disabled_sections(){
        let raw="#[testing]\n# Package Monitor disabled extra | [extra]\n# Package Monitor disabled extra | Include = example\n# Package Monitor disabled other | [wrong]";
        assert_eq!(disabled(raw),BTreeSet::from(["extra"]));
    }
    #[test]fn config_policy(){
        let mut row=json!({"reasons":[],"level":0});
        assess(&mut row,"# SigLevel = Never\nSigLevel = Required DatabaseOptional\nServer = https://example.test");
        assert_eq!(row["level"],0);
        assess(&mut row,"Server = http://example.test\nXferCommand = custom");
        assert_eq!(row["level"],1);
        assess(&mut row,"SigLevel = Required TrustAll");
        assert_eq!(row["level"],2);
    }
}
