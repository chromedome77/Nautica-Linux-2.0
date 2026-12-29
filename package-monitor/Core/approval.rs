use super::*;
// The monitor never runs an installer. Only the interactive window can hand off to Pacific Admin.
fn ready(r:&Value,at:u64)->Result<()> {
    if r["at"]!=at || !matches!(now().checked_sub(at),Some(0..=900)){return Err("Report changed or expired. Verify archives again.")}
    if r["lock"]!=false || r["plan"]!=true || r["full"]!=true || r["source"]!="Arch mirror" ||
       r["feeds"]["arch"]!=true || s(&r["feeds"],"kev").is_empty() || !r["feeds"]["news"].as_array().is_some_and(|n|!n.is_empty()) || r["files"]!=true{
        return Err("Check coverage is incomplete. Resolve the missing checks and verify again.")
    }
    let rows=r["rows"].as_array().ok_or("No saved review")?;
    if rows.iter().any(|p|p["level"].as_i64().unwrap_or(2)>=2){return Err("Resolve priority alerts before continuing.")}
    let mut count=0;
    for p in rows.iter().filter(|p|p["scope"]=="Pending"){
        if !p["elf"]["small"].is_u64(){return Err("Verify archive architectures before continuing.")}
        if p["runtimeChecked"]!=true || !p["runtimeMissing"].as_array().is_some_and(Vec::is_empty){
            return Err("Resolve pending runtime requirements and verify again.")
        }
        if !stable(s(p,"repo")) || !digest(s(p,"digest")) || !s(p,"archive").starts_with("SHA-256,") || !p["verifiedAt"].is_u64(){
            return Err("All pending archives must pass verification first.")
        }
        count+=1;
    }
    if count==0{return Err("No pending packages")}
    Ok(())
}
fn same_plan(rows:&[Value],current:&HashMap<String,Meta>)->bool{
    let pending:Vec<_>=rows.iter().filter(|p|p["scope"]=="Pending").collect();
    current.len()==pending.len() && pending.iter().all(|p|current.get(s(p,"name")).is_some_and(|m|
        p["version"]==m.version && p["digest"]==m.sha && p["repo"]==m.repo && p["bytes"]==m.size))
}
pub fn preflight(db:&store::Store,dir:&Path,at:u64)->Result<()>{
    let report=db.read(false)?;
    ready(&report,at)?;
    let repos=sources()?;
    let plan=research::mirror(dir,&repos).ok_or("Cannot recheck the Arch mirror.")?;
    let rows=report["rows"].as_array().unwrap();
    if !same_plan(rows,&plan){return Err("Upgrade plan changed. Verify again before approval.")}
    let config=config::inspect(&repos,Path::new(&env::var_os("HOME").unwrap()));
    if config.iter().any(|p|!rows.iter().any(|old|old["scope"]=="Config" && p["name"]==old["name"] && p["digest"]==old["digest"] && p["version"]==old["version"] && p["source"]==old["source"])) ||
      rows.iter().any(|p|p["scope"]=="Config" && p["version"]!="Removed" && !config.iter().any(|r|r["name"]==p["name"])){
        return Err("Configuration changed. Review the new settings first.")
    }
    let installed:HashSet<_>=rows.iter().filter(|r|r["scope"]=="Installed").map(|r|format!("{} {}",s(r,"name"),s(r,"version"))).collect();
    let actual=query(PAC,&["-Q"])?;
    if actual.lines().count()!=installed.len() || actual.lines().any(|l|!installed.contains(l)) || Path::new("/var/lib/pacman/db.lck").exists(){
        return Err("Installed packages changed or pacman is busy. Run a new review.")
    }
    ready(&db.read(false)?,at)
}
#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn require_current_verified_report(){
        let at=now();
        let mut r=json!({"at":at,"plan":true,"files":true,"full":true,"lock":false,"source":"Arch mirror","feeds":{"arch":true,"news":["notice"],"kev":"catalog"},
            "rows":[{"scope":"Pending","elf":{"small":0},"repo":"extra","digest":"a".repeat(64),"archive":"SHA-256, trusted signature and identity match","verifiedAt":at,"runtimeChecked":true,"runtimeMissing":[],"level":1}]});
        assert!(ready(&r,at).is_ok());assert!(ready(&r,at-1).is_err());
        r["rows"][0]["runtimeMissing"]=json!(["lib>=2"]);assert!(ready(&r,at).is_err());r["rows"][0]["runtimeMissing"]=json!([]);
        r["lock"]=json!(true);assert!(ready(&r,at).is_err());r["lock"]=json!(false);
        r["rows"][0]["level"]=json!(2);assert!(ready(&r,at).is_err());
        r["rows"][0]["level"]=json!(0);r["rows"][0]["archive"]=json!("Not cached");assert!(ready(&r,at).is_err());
        r["rows"]=json!([]);assert!(ready(&r,at).is_err());
    }
    #[test]fn detect_drift(){
        let hash="f".repeat(64);
        let items=parse(&format!("example\t1-1\tcore\texample.tar\t{hash}\t10\tany\texample\t\tTeam\t\t\t\t\tExample")).unwrap();
        let mut rows=vec![json!({"scope":"Pending","name":"example","repo":"core","version":"1-1","digest":hash,"bytes":10})];
        assert!(same_plan(&rows,&items));rows[0]["version"]=json!("1-2");assert!(!same_plan(&rows,&items));
        rows[0]["version"]=json!("1-1");rows[0]["digest"]=json!("0".repeat(64));assert!(!same_plan(&rows,&items));
        assert!(!same_plan(&[],&items));
    }
}
