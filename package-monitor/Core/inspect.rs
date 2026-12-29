use super::*;
use std::{io::Read,collections::BTreeSet};
fn archive(path:&str,args:&[&str],member:&str,limit:u64)->Option<String>{
    let mut cmd=command("/usr/bin/bsdtar");
    cmd.args(args).arg(path);
    if !member.is_empty(){cmd.arg(member);}
    let mut child=cmd.stdout(Stdio::piped()).stderr(Stdio::null()).spawn().ok()?;
    let mut bytes=vec![];
    let n=child.stdout.take()?.take(limit+1).read_to_end(&mut bytes);
    let status=child.wait().ok()?;
    (status.success() && n.ok()? as u64<=limit).then(||String::from_utf8(bytes).ok())?
}
fn paths(list:&str,installed:Option<&str>)->Value{
    let mut files=BTreeSet::new();
    let mut attention=vec![];
    let mut unsafe_path=false;
    for path in list.lines(){
        if path.starts_with('/') || path.split('/').any(|x|x==".."){unsafe_path=true}
        if path.ends_with('/') || matches!(path,".PKGINFO"|".MTREE"|".BUILDINFO"){continue}
        if matches!(path,".INSTALL"|".CHANGELOG") {
            if path==".INSTALL"{attention.push(path)}
            continue
        }
        if path.starts_with("usr/lib/systemd/") || path.starts_with("etc/systemd/") || path.ends_with(".hook") ||
          path.starts_with("etc/sudoers") || path.starts_with("etc/ld.so.") || path.starts_with("etc/pam.d/") ||
          path.starts_with("etc/cron") || path.starts_with("etc/profile.d/") || path.starts_with("etc/xdg/autostart/"){attention.push(path)}
        files.insert(path);
    }
    let mut data=json!({"count":files.len(),"special":attention.iter().take(30).map(|v|clean(v)).collect::<Vec<_>>(),"specialCount":attention.len(),"unsafe":unsafe_path});
    if let Some(local)=installed{
        let old=local.lines().filter(|p|!p.ends_with('/')).map(|p|p.trim_start_matches('/')).collect::<BTreeSet<_>>();
        let added=files.difference(&old);let removed=old.difference(&files);
        data["added"]=json!(added.clone().count());data["removed"]=json!(removed.clone().count());
        data["examples"]=json!(added.take(12).map(|p|format!("+ {}",clean(p))).chain(removed.take(12).map(|p|format!("− {}",clean(p)))).collect::<Vec<_>>());
    }
    data
}
pub fn details(p:&mut Value,path:&str,status:&str){
    if let Some(sig)=status.lines().find_map(|l|l.strip_prefix("[GNUPG:] VALIDSIG ").and_then(|x|x.split_whitespace().next())){p["fingerprint"]=json!(clean(sig))}
    if let Some((_,uid))=status.lines().find_map(|l|l.strip_prefix("[GNUPG:] GOODSIG ").and_then(|x|x.split_once(' '))){p["signer"]=json!(author(uid))}
    if let Some(list)=archive(path,&["-tf"],"",8<<20){
        let old=if s(p,"before").is_empty(){None}else{query(PAC,&["-Qlq","--",s(p,"name")]).ok()};
        let data=paths(&list,old.as_deref());
        if data["unsafe"]==true{flag(p,2,"Unsafe archive path. Stop and review the archive.")}
        if data["specialCount"]!=0{flag(p,1,"Archive includes install actions or system configuration. Inspect the paths in Security.")}
        p["payload"]=data;
    }else{flag(p,1,"Archive file list unavailable.")}
    if let Some(info)=archive(path,&["-xOf"],".BUILDINFO",2<<20){
        let fields:HashMap<_,_>=info.lines().filter_map(|l|l.split_once(" = ")).collect();
        if let Some(sha)=fields.get("pkgbuild_sha256sum").filter(|s|digest(s)){p["recipe"]=json!(sha)}
        if let Some(tool)=fields.get("buildtool"){p["builder"]=json!(clean(tool))}
        if fields.get("pkgbase")!=Some(&s(p,"base")) || fields.get("pkgver")!=Some(&s(p,"version")) ||
            fields.get("pkgname")!=Some(&s(p,"name")){flag(p,2,"Signed build metadata and package identity disagree.")}
    }
}
fn tag_hash(base:&str,version:&str)->Option<String>{
    if !token(base)|| !token(version){return None}
    let tag=version.replace(':',"-");
    let data=research::get(&format!("https://gitlab.archlinux.org/archlinux/packaging/packages/{base}/-/raw/{tag}/PKGBUILD"),512<<10)?;
    let raw=std::str::from_utf8(&data).ok()?;
    if raw.trim_start().starts_with('<') || !raw.lines().any(|l|l.starts_with("pkgname=")){return None}
    let mut proc=command("/usr/bin/sha256sum").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().ok()?;
    let ok=proc.stdin.take()?.write_all(&data).is_ok();
    let out=proc.wait_with_output().ok()?;
    if !ok || !out.status.success(){return None}
    Some(std::str::from_utf8(&out.stdout).ok()?.split_whitespace().next()?.to_owned())
}
pub fn recipes(rows:&mut [Value]){
    let ids=rows.iter().filter(|p|stable(s(p,"repo")) && digest(s(p,"recipe"))).map(|p|(s(p,"base").to_owned(),s(p,"version").to_owned())).collect::<BTreeSet<_>>();
    let mut checked=HashMap::new();
    for group in ids.into_iter().take(64).collect::<Vec<_>>().chunks(4){
        thread::scope(|scope|{
            let tasks:Vec<_>=group.iter().map(|(base,v)|scope.spawn(||((base.clone(),v.clone()),tag_hash(base,v)))).collect();
            for task in tasks{if let Ok((key,Some(sha)))=task.join(){checked.insert(key,sha);}}
        });
    }
    for p in rows{
        if let Some(sha)=checked.get(&(s(p,"base").into(),s(p,"version").into())).filter(|_|digest(s(p,"recipe"))){
            p["tagDigest"]=json!(sha);
            if p["recipe"]!=p["tagDigest"]{flag(p,2,"Tagged PKGBUILD differs from the signed build record. Check the source before approval.")}
        }
    }
}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn inspect_paths(){
        let r=paths(".BUILDINFO\n.MTREE\n.PKGINFO\n.INSTALL\nusr/\nusr/lib/a\nusr/lib/systemd/system/new.service\n",Some("/usr/\n/usr/lib/a\n/usr/lib/b\n"));
        assert_eq!(r["specialCount"],2);assert_eq!(r["added"],1);assert_eq!(r["removed"],1);assert_eq!(r["count"],2);
        assert_eq!(r["unsafe"],false);assert_eq!(paths("usr/../x\n",None)["unsafe"],true);
    }
}
