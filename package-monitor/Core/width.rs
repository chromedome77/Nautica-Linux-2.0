use super::*;
use std::{io::Read,os::unix::fs::{OpenOptionsExt,MetadataExt},collections::BTreeSet};

unsafe extern "C"{
    fn x86_width(h:*const u8)->i32;
    fn archive_widths(path:*const i8,small:*mut u32,native:*mut u32)->bool;
}
fn width(h:&[u8;20])->i32{unsafe{x86_width(h.as_ptr())}}
fn read(file:fs::File)->Option<i32>{
    let mut h=[0;20];
    let mut f=file;
    f.read_exact(&mut h).ok()?;
    Some(width(&h))
}
pub fn archive(p:&mut Value,path:&str){
    let (mut small,mut native)=(0,0);
    if unsafe{archive_widths(c(path).as_ptr(),&mut small,&mut native)}{
        p["elf"]=json!({"small":small,"native":native,"missed":0,"examples":[]});
    }else{flag(p,2,"Could not inspect the archive’s binary formats. Verify again before approval.")}
}
pub fn installed(p:&mut Value,path:&Path){
    let Ok(list)=fs::read_to_string(path) else{return};
    let (mut small,mut native,mut missed)=(0,0,0);
    let mut examples=vec![];
    for entry in list.lines().take_while(|s|*s!="%BACKUP%"){
        if entry.ends_with('/') || !entry.starts_with("usr/") && !entry.starts_with("opt/") || entry.split('/').any(|s|s==".."){continue}
        let file=Path::new("/").join(entry);
        let Ok(meta)=file.symlink_metadata() else{missed+=1;continue};
        if !meta.is_file() || meta.len()<20 || (meta.mode()&0o111==0 && !entry.contains(".so") && !entry.starts_with("usr/lib32/")){continue}
        // Linux O_NOFOLLOW and O_NONBLOCK keep a substituted symlink or pipe out of a check.
        let handle=fs::OpenOptions::new().read(true).custom_flags(0o400000|0o4000).open(&file).ok();
        match handle.and_then(read){
            Some(32)=>{small+=1;if examples.len()<5{examples.push(clean(entry))}},
            Some(64)=>native+=1,
            None=>missed+=1,
            _=>{}
        }
    }
    p["elf"]=json!({"small":small,"native":native,"missed":missed,"examples":examples});
}
fn dependencies(p:&Value)->Vec<String>{
    p["runtime"].as_array().into_iter().flatten().filter_map(Value::as_str).map(dep)
        .filter(|d|d.starts_with("lib32-") && token(d)).collect::<BTreeSet<_>>().into_iter().collect()
}
fn support(p:&Value)->bool{
    p["elf"]["small"].as_u64().unwrap_or(0)>0 || s(p,"name").starts_with("lib32-") ||
        matches!(s(p,"arch"),"i386"|"i486"|"i586"|"i686") || !dependencies(p).is_empty()
}
pub fn assess(p:&mut Value,old:Option<&Value>){
    if !support(p){return}
    p["compat"]=json!(dependencies(p));
    if p["scope"]!="Pending"{return}
    let existing=old.is_some_and(support);
    let added_code=p["elf"]["small"].as_u64().unwrap_or(0)>0 && !old.is_some_and(|v|v["elf"]["small"].as_u64().unwrap_or(0)>0);
    if !existing || added_code{
        flag(p,2,"64-bit policy blocks newly introduced 32-bit software or dependencies. Review the full plan.")
    }else{
        flag(p,1,"Updates existing 32-bit support. Review its users before removing it. Avoid skipping individual updates.")
    }
}
pub fn processes(names:bool)->Result<Value>{
    let (mut small,mut native,mut unknown,mut kernel)=(0,0,0,0);
    let mut found=BTreeSet::new();
    for entry in fs::read_dir("/proc").map_err(|_|"Process list unavailable.")?.flatten(){
        if !entry.file_name().as_encoded_bytes().iter().all(u8::is_ascii_digit){continue}
        let path=entry.path().join("exe");
        match fs::File::open(&path).ok().and_then(read){
            Some(32)=>{
                small+=1;
                if names && let Ok(exe)=path.read_link() && let Some(name)=exe.file_name(){
                    found.insert(clean(&name.to_string_lossy()));
                }
            },
            Some(64)=>native+=1,
            _=>{
                let status=fs::read_to_string(entry.path().join("status")).unwrap_or_default();
                if status.lines().any(|l|l.strip_prefix("Kthread:").is_some_and(|f|f.trim()=="1")){kernel+=1}else{unknown+=1}
            },
        }
    }
    Ok(json!({"at":now(),"small":small,"native":native,"unknown":unknown,"kernel":kernel,"names":found}))
}

#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn widths_and_scope(){
        let mut h=*b"\x7fELF\x01\x01\x01\0\0\0\0\0\0\0\0\0\x03\0\x03\0";
        assert_eq!(width(&h),32);h[18]=62;assert_eq!(width(&h),32);
        h[4]=2;assert_eq!(width(&h),64);h[16]=1;assert_eq!(width(&h),0);
        h[16]=2;h[18]=40;assert_eq!(width(&h),0);
        assert!(!support(&json!({"arch":"x86_64","repo":"multilib","name":"rules"})));
        assert!(support(&json!({"arch":"x86_64","runtime":["lib32-test>=2"]})));
    }
    #[test]fn do_not_suppress_security_updates(){
        let new=json!({"scope":"Pending","name":"lib32-test","elf":{"small":1},"level":0,"reasons":[]});
        let mut p=new.clone();assess(&mut p,None);assert_eq!(p["level"],2);
        let mut p=new.clone();assess(&mut p,Some(&new));assert_eq!(p["level"],1);
        let mut p=new.clone();p["name"]=json!("mixed");assess(&mut p,Some(&json!({"name":"mixed","elf":{"native":1}})));
        assert_eq!(p["level"],2);
        let mut p=new.clone();p["level"]=json!(2);assess(&mut p,Some(&new));assert_eq!(p["level"],2);
    }
}
