use super::*;
fn evidence(home:&Path,package:&Path,name:&str,v:&str,arch:&str,mtree:&Path)->Option<String>{
    if !package.symlink_metadata().ok()?.is_file(){return None}
    let tool=env::current_exe().ok()?.parent()?.join("repack");
    let result=command(tool.to_str()?).env("HOME",home).arg("verify").arg(package).output().ok()?;
    let key=std::str::from_utf8(&result.stdout).ok()?.trim();
    if !result.status.success() || key.len()!=40 || !key.bytes().all(|b|b.is_ascii_hexdigit()){return None}
    if unsafe{inspect_archive(c(package.to_str()?).as_ptr(),c(name).as_ptr(),c(v).as_ptr(),c(arch).as_ptr())}!=1{return None}
    let seen=fs::read(mtree).ok()?;
    if seen.is_empty() || seen.len()>32<<20{return None}
    let data=command("/usr/bin/bsdtar").arg("-xOf").arg(package).arg(".MTREE").output().ok()?;
    (data.status.success() && seen==data.stdout).then(||key.to_owned())
}
pub fn assess(p:&mut Value,home:&Path,installed:&Path,arch:&str,packager:&str,identity:&str){
    if !token(arch) || identity.is_empty() || identity!=packager{return}
    let (name,v)=(s(p,"name"),s(p,"version"));
    let package=home.join(".local/state/nautica-package-monitor/repacked").join(format!("{name}-{v}-{arch}.pkg.tar.zst"));
    if let Some(key)=evidence(home,&package,name,v,arch,&installed.join("mtree")){
        p["localSigner"]=json!(key);
        p["signature"]=json!("Local repack · pinned signature and installed manifest match");
        flag(p,1,"Locally repackaged. Check local changes before replacing this build.");
    }else{
        flag(p,2,"Local repackager identity claimed. The pinned signature and installed manifest could not be confirmed.");
    }
}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn claimed_identity_is_not_proof(){
        let mut row=json!({"name":"test","version":"1-1","level":0,"reasons":[]});
        let missing=Path::new("/nonexistent");
        assess(&mut row,missing,missing,"any","Other","Local");
        assert_eq!(row["level"],0);
        assess(&mut row,missing,missing,"any","Local","Local");
        assert_eq!(row["level"],2);assert!(row["localSigner"].is_null());
    }
}
