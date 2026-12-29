// This executable has no setuid permissions. Only an explicit Pacific Admin action runs --apply as root.
mod common;
use common::*;
use std::{env,fs::{self,File,OpenOptions},io::Write,os::unix::{fs::{MetadataExt,OpenOptionsExt,PermissionsExt},process::CommandExt},path::Path,process::Command};
unsafe extern "C"{fn geteuid()->u32;}
const CONF:&str="/etc/pacman.conf";
fn unlocked()->Result<()>{
    match Path::new("/var/lib/pacman/db.lck").try_exists(){Ok(false)=>Ok(()),_=>Err("Pacman is busy. Wait for the transaction to finish.")}
}
fn remove(name:&str,version:&str,apply:bool)->Result<()>{
    if !token(name)|| !token(version){return Err("Invalid cleanup target")}
    let files=fs::read_to_string(Path::new(LOCAL).join(format!("{name}-{version}/files"))).map_err(|_|"The installed version changed. Check again.")?;
    if protected(name,&files){return Err("This package contains protected system files.")}
    if !query(PAC,&["-Qdtq","--",name]).is_ok_and(|out|out.trim()==name){return Err("This package is no longer an unused dependency.")}
    let preview=query(PAC,&["--print","--remove","--print-format","%n %v","--",name])?;
    if preview.trim()!=format!("{name} {version}"){return Err("The removal plan changed. Check again.")}
    unlocked()?;
    if apply{
        let _=Command::new(PAC).env_clear().env("PATH","/usr/bin").env("LANG","C.UTF-8").env("HOME","/root")
            .args(["--remove","--",name]).exec();
        return Err("Could not start pacman.")
    }
    Ok(())
}
fn rewrite(original:&str,repo:&str,enable:bool)->Result<String>{
    if !token(repo)||repo=="options"{return Err("Invalid repository name")}
    let header=format!("[{repo}]");
    let mut out=String::new();
    let mut inside=false;
    let mut found=false;
    for line in original.split_inclusive('\n'){
        let content=line.split('#').next().unwrap().trim();
        if content.starts_with('['){
            inside=content==header;
            if inside{
                if found || enable{return Err("Repository is duplicated or already enabled.")}
                found=true;
            }
        }
        if let Some((name,raw))=marked(line){
            if name==repo{
                if !enable{return Err("Repository is already disabled.")}
                let directive=raw.split('#').next().unwrap().trim();
                if directive.starts_with('['){
                    if directive!=header || found{return Err("Conflicting disabled repository markers.")}
                    found=true;inside=true;
                }
                if !inside || !found || directive.is_empty(){return Err("Incomplete disabled repository markers.")}
                out.push_str(raw);continue
            }
        }
        if inside && !content.is_empty(){
            if enable{return Err("Repository changed while disabled. Review the configuration.")}
            out.push_str(&format!("{MARK}{repo} | "));
        }
        out.push_str(line)
    }
    if !found{return Err("No matching section in /etc/pacman.conf. Check included files or refresh.")}
    Ok(out)
}
fn repos(path:&Path)->Result<Vec<String>>{
    let text=query("/usr/bin/pacman-conf",&["--config",path.to_str().ok_or("Unsupported path")?,"--repo-list"])?;
    Ok(text.lines().map(str::to_string).collect())
}
fn hash(path:&Path)->Result<String>{
    let out=query("/usr/bin/sha256sum",&[path.to_str().ok_or("Unsupported path")?])?;
    Ok(out.split_whitespace().next().unwrap_or("").into())
}
fn save(path:&Path,raw:&str)->Result<File>{
    let mut f=OpenOptions::new().write(true).create_new(true).mode(0o600).open(path).map_err(|_|"Cannot create a private configuration copy.")?;
    f.write_all(raw.as_bytes()).and_then(|_|f.sync_all()).map_err(|_|"Could not save configuration.")?;
    Ok(f)
}
fn change(path:&Path,repo:&str,expected:&str,enable:bool,apply:bool)->Result<()>{
    let src=File::open(path).map_err(|_|"Configuration unavailable.")?;
    src.try_lock().map_err(|_|"Another edit is in progress.")?;
    let meta=path.symlink_metadata().map_err(|_|"Cannot check configuration.")?;
    if !meta.is_file() || meta.nlink()!=1 || meta.mode()&0o7022!=0 || meta.len()>4<<20 ||
        (apply && meta.uid()!=unsafe{geteuid()}){return Err("Unsafe configuration permissions or file type.")}
    if !digest(expected)|| hash(path)?!=expected{return Err("Pacman configuration changed. Run Check Now and review again.")}
    let original=fs::read_to_string(path).map_err(|_|"Cannot read configuration.")?;
    let next=rewrite(&original,repo,enable)?;
    if rewrite(&next,repo,!enable)?!=original{return Err("Cannot safely reverse this edit.")}
    let before=repos(path)?;
    if before.iter().any(|n|n==repo)==enable{return Err("Effective repository settings changed. Check again.")}
    if before.len()<=1 && !enable{return Err("Keep at least one repository enabled.")}
    if !apply{return Ok(())}
    let parent=path.parent().unwrap();
    let temp=parent.join(format!(".pacman.conf.monitor.{}",std::process::id()));
    let f=save(&temp,&next)?;
    let result=(||{
        let after=repos(&temp)?;
        let without=|list:&[String]|list.iter().filter(|n|n.as_str()!=repo).cloned().collect::<Vec<_>>();
        if after.iter().filter(|n|n.as_str()==repo).count()!=enable as usize || without(&before)!=without(&after){
            return Err("This edit would change other repositories. Review included configurations.")
        }
        if f.metadata().map_err(|_|"Unable to check staged file.")?.gid()!=meta.gid(){return Err("Cannot preserve the configuration group.")}
        f.set_permissions(fs::Permissions::from_mode(meta.mode()&0o777)).and_then(|_|f.sync_all()).map_err(|_|"Cannot preserve file permissions.")?;
        let backup=parent.join(format!("pacman.conf.monitor-{expected}.bak"));
        if backup.exists(){
            if !backup.symlink_metadata().is_ok_and(|m|m.is_file() && m.mode()&0o077==0 && m.uid()==meta.uid()) || hash(&backup)?!=expected{
                return Err("The existing backup does not match.")
            }
        }else{save(&backup,&original)?;}
        if hash(&backup)?!=expected || hash(path)?!=expected{return Err("Configuration changed. Edit cancelled.")}
        if !cfg!(test){unlocked()?}
        fs::rename(&temp,path).map_err(|_|"Cannot replace the configuration.")?;
        File::open(parent).and_then(|f|f.sync_all()).map_err(|_|"Configuration saved. Check disk synchronization.")?;
        Ok(())
    })();
    if result.is_err(){let _=fs::remove_file(temp);}
    result
}
fn run()->Result<()>{
    let args:Vec<_>=env::args().skip(1).collect();
    let [mode,action,name,expected]=args.as_slice() else{return Err("Missing package action")};
    let apply=match mode.as_str(){"--preview"=>false,"--apply" if unsafe{geteuid()}==0=>true,_=>return Err("Use Pacific Admin for changes.")};
    unlocked()?;
    match action.as_str(){
        "remove"=>remove(name,expected,apply),
        "enable"|"disable"=>change(Path::new(CONF),name,expected,action=="enable",apply),
        _=>Err("Unknown action")
    }
}
fn main(){if let Err(e)=run(){eprintln!("{e}");std::process::exit(1)}}

#[cfg(test)]
mod tests{
    use super::*;
    const ORIGINAL:&str="[options]\nArchitecture = auto\n[core]\nServer = https://example.invalid/core\n# untouched\n\n#[optional]\n#Server = old\n[extra]\nServer = https://example.invalid/extra\n";
    #[test]fn precise_and_reversible(){
        let changed=rewrite(ORIGINAL,"core",false).unwrap();
        assert!(changed.contains("# Package Monitor disabled core | [core]\n# Package Monitor disabled core | Server = "));
        assert!(changed.ends_with(&ORIGINAL[ORIGINAL.find("# untouched").unwrap()..]));
        assert_eq!(rewrite(&changed,"core",true).unwrap(),ORIGINAL);
        for name in ["options","optional","unknown","../core","-bad"]{assert!(rewrite(ORIGINAL,name,false).is_err())}
        assert!(rewrite(&changed,"core",false).is_err());assert!(rewrite(ORIGINAL,"extra",true).is_err());
        assert!(rewrite(&format!("{ORIGINAL}[core]\n"),"core",false).is_err());
        let again=rewrite(&changed,"extra",false).unwrap();
        assert_eq!(rewrite(&again,"extra",true).unwrap(),changed);
    }
    #[test]fn stage_validate_backup_restore(){
        let root=std::env::temp_dir().join(format!("nautica-repo-test-{}",std::process::id()));
        fs::create_dir(&root).unwrap();
        let path=root.join("pacman.conf");
        save(&path,ORIGINAL).unwrap();
        let original=hash(&path).unwrap();
        change(&path,"extra",&original,false,false).unwrap();
        assert_eq!(hash(&path).unwrap(),original);
        change(&path,"extra",&original,false,true).unwrap();
        assert_eq!(repos(&path).unwrap(),["core"]);
        assert_eq!(fs::read_to_string(root.join(format!("pacman.conf.monitor-{original}.bak"))).unwrap(),ORIGINAL);
        assert!(change(&path,"extra",&original,true,true).is_err());
        let now=hash(&path).unwrap();
        assert!(change(&path,"core",&now,false,true).is_err());
        change(&path,"extra",&now,true,true).unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(),ORIGINAL);
        assert_eq!(repos(&path).unwrap(),["core","extra"]);
        let link=root.join("link");std::os::unix::fs::symlink(&path,&link).unwrap();
        assert!(change(&link,"extra",&original,false,true).is_err());
        fs::remove_dir_all(root).unwrap()
    }
}
