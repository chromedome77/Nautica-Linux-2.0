use super::*;
use std::collections::BTreeSet;

pub struct Usage<'a>{pub required:Vec<&'a str>,pub optional:Vec<&'a str>,pub role:&'static str}
// Pacman's reverse lookup resolves virtual providers and version constraints.
pub fn usage(raw:&str)->Result<HashMap<&str,Usage<'_>>>{
    let mut out=HashMap::new();
    for block in raw.trim().split("\n\n"){
        let fields:HashMap<_,_>=block.lines().filter(|l|!l.starts_with(' ')).filter_map(|l|l.split_once(':').map(|(k,v)|(k.trim(),v.trim()))).collect();
        let list=|k:&str|->Result<Vec<&str>>{
            let value=fields.get(k).ok_or("Missing dependency information")?;
            if *value=="None"{return Ok(vec![])}
            let items:Vec<_>=value.split_whitespace().collect();
            if items.is_empty() || !items.iter().all(|v|token(v)){return Err("Invalid reverse dependencies")}
            Ok(items)
        };
        let name=*fields.get("Name").ok_or("Missing package name")?;
        let required=list("Required By")?;
        let optional=list("Optional For")?;
        let role=match fields.get("Install Reason").copied(){
            Some("Explicitly installed")=>"Explicit",
            Some("Installed as a dependency for another package")=>"Dependency",
            _=>"Unknown",
        };
        out.insert(name,Usage{required,optional,role});
    }
    Ok(out)
}
fn supplies(req:&str,name:&str,version:&str)->bool{
    let Some(rest)=req.strip_prefix(name) else{return false};
    if rest.is_empty(){return true}
    if version.is_empty(){return false}
    for op in [">=","<=","=",">","<"]{
        if let Some(want)=rest.strip_prefix(op){
            if want.is_empty(){return false}
            let c=cmp(version,want);
            return match op{"="=>c==0,"<"=>c<0,">"=>c>0,"<="=>c<=0,_=>c>=0}
        }
    }
    false
}
pub fn provider<'a>(req:&str,plan:&'a HashMap<String,Meta>)->Option<&'a str>{
    plan.iter().filter(|(name,p)|supplies(req,name,&p.version) || p.provides.iter().any(|pr|{
        let (n,v)=pr.split_once('=').unwrap_or((pr,""));
        supplies(req,n,v)
    })).map(|(name,_)|name.as_str()).min()
}
fn classify(p:&mut Value,missing:&HashSet<String>,checked:bool,plan:Option<&HashMap<String,Meta>>){
    let mut absent=vec![];let mut planned=vec![];
    for d in p["runtime"].as_array().into_iter().flatten().filter_map(|v|v.as_str()).filter(|d|missing.contains(*d)){
        if let Some(pkg)=plan.filter(|_|p["scope"]=="Pending").and_then(|items|provider(d,items)){
            planned.push(if pkg==dep(d){d.to_string()}else{format!("{d} via {pkg}")})
        }else{absent.push(d.to_owned())}
    }
    if !absent.is_empty(){flag(p,2,if p["scope"]=="Pending"{"The plan has unresolved runtime requirements. Check the package versions."}else{"An installed runtime requirement is missing. Check the installed dependency chain."})}
    if !checked{flag(p,1,"Dependency check unavailable. Run Check Now again.")}
    p["runtimeMissing"]=json!(absent);
    p["covered"]=json!(planned);
    let needs=p.as_object_mut().unwrap().remove("needs").unwrap_or_default();
    let build:BTreeSet<_>=needs.as_array().into_iter().flatten().filter_map(|x|x.as_str()).filter(|d|missing.contains(*d)).collect();
    p["missing"]=json!(build);
    p["buildChecked"]=json!(checked && needs.is_array());
    p["runtimeChecked"]=json!(checked);
}
pub fn assess(rows:&mut [Value],plan:Option<&HashMap<String,Meta>>){
    let deps:HashSet<_>=rows.iter().flat_map(|r|[&r["needs"],&r["runtime"]]).flat_map(|v|v.as_array().into_iter().flatten()).filter_map(|x|x.as_str()).collect();
    let valid=deps.iter().all(|d|!d.starts_with('-') && d.len()<=240 && !d.contains('\0'));
    let check=if valid && !deps.is_empty(){command(PAC).args(["-T","--"]).args(&deps).output().ok().filter(|r|matches!(r.status.code(),Some(0|127)) && r.stderr.is_empty())}else{None};
    let missing:HashSet<_>=check.as_ref().map(|r|String::from_utf8_lossy(&r.stdout).lines().map(str::to_owned).collect()).unwrap_or_default();
    for p in rows{classify(p,&missing,check.is_some(),plan)}
}

#[cfg(test)]mod tests{
    use super::*;
    #[test]fn separate_build_and_runtime(){
        let plan=parse("media\t2-1\tcore\tarchive\tsha\t24\tany\tmedia\t\tTeam\t\t\t\tcodec=3 virtual\tA").unwrap();
        let missing=HashSet::from(["compiler".into(),"media=2-1".into(),"codec>=2".into()]);
        let mut p=json!({"scope":"Pending","needs":["compiler","compiler"],"runtime":["media=2-1","codec>=2"],"level":0,"reasons":[]});
        classify(&mut p,&missing,true,Some(&plan));
        assert_eq!(p["missing"],json!(["compiler"]));assert_eq!(p["covered"],json!(["media=2-1","codec>=2 via media"]));assert_eq!(p["level"],0);
        assert!(provider("media=2-2",&plan).is_none());assert!(provider("virtual>=1",&plan).is_none());
        assert!(provider("codec<3",&plan).is_none());assert_eq!(provider("virtual",&plan),Some("media"));
        p["scope"]=json!("Installed");classify(&mut p,&missing,true,Some(&plan));
        assert_eq!(p["runtimeMissing"].as_array().unwrap().len(),2);assert_eq!(p["level"],2);
    }
    #[test]fn protected_system_paths(){
        assert!(protected("linux-zen","%FILES%\nusr/lib/modules/6/vmlinuz"));
        assert!(protected("bootloader","boot/efi/file"));
        assert!(protected("helper","usr/lib/systemd/system/helper.service"));
        assert!(protected("networkmanager","usr/bin/tool"));
        assert!(!protected("example","usr/bin/example"));
    }
    #[test]fn reverse_usage(){
        let u=usage("Name : lib\nRequired By : ui  web\nOptional For : player\nInstall Reason : Explicitly installed\n").unwrap();
        assert_eq!(u["lib"].required,["ui","web"]);assert_eq!(u["lib"].optional,["player"]);assert_eq!(u["lib"].role,"Explicit");
        assert!(usage("Name : lib\nRequired By : None").is_err());
    }
}

fn protected(name:&str,files:&str)->bool{
    matches!(name,"base"|"base-devel"|"grub"|"systemd"|"pacman"|"linux"|"linux-lts"|"networkmanager"|"bash"|"sudo"|"openssh"|"polkit"|"glibc"|"mkinitcpio"|"dracut"|"archlinux-keyring") ||
    name.starts_with("pacific-") || name.starts_with("nautica-") ||
    files.lines().any(|path|["boot/","efi/","usr/lib/modules/","usr/lib/firmware/","usr/lib/systemd/","usr/share/libalpm/hooks/","etc/","usr/lib/initcpio/","usr/lib/NetworkManager/"].iter().any(|root|path.starts_with(root)))
}
pub fn cleanup(rows:&mut [Value],plan:&HashMap<String,Meta>){
    let Ok(list)=query(PAC,&["-Qdtq"]) else{return};
    let orphans:HashSet<_>=list.lines().collect();
    for p in rows.iter_mut().filter(|p|p["scope"]=="Installed" && p["role"]=="Dependency" && p["level"]==0 && p["users"]==json!([]) && p["optionalUsers"]==json!([]) && p["runtimeChecked"]==true && p["files"]=="No tracked differences reported"){
        let name=s(p,"name");
        if !orphans.contains(name) || !stable(s(p,"repo")) || plan.contains_key(name){continue}
        let root=Path::new(LOCAL).join(format!("{}-{}",name,s(p,"version")));
        let (Ok(files),Ok(record))=(fs::read_to_string(root.join("files")),fs::read_to_string(root.join("desc"))) else{continue};
        if protected(name,&files){continue}
        let aliases:HashSet<_>=record.split("\n\n").find_map(|f|f.strip_prefix("%PROVIDES%\n")).unwrap_or("").lines().map(dep).chain([name.to_owned()]).collect();
        if plan.values().any(|m|m.deps.iter().chain(&m.needs).any(|d|aliases.contains(&dep(d)))){continue}
        // Pacman must also return a non-mutating, single-target removal preview.
        let Ok(out)=query(PAC,&["-Rp","--print-format","%n %s","--",name]) else{continue};
        let Some((target,size))=out.trim().split_once(' ') else{continue};
        if target!=name{continue}
        if let Ok(bytes)=size.parse::<u64>(){p["cleanupBytes"]=json!(bytes)}
    }
}
