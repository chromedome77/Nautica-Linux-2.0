use super::*;
use std::ffi::{CStr,c_void};
type Handle=*mut c_void;
unsafe extern "C" {
    fn db_open(path:*const i8)->Handle;
    fn db_close(db:Handle);
    fn db_read(db:Handle,mode:i32)->*mut i8;
    fn sqlite3_free(ptr:Handle);
    fn db_begin(db:Handle)->bool;
    fn db_store(db:Handle,values:*const *const i8)->bool;
    fn db_finish(db:Handle,report:*const i8)->bool;
}
pub struct Store(Handle);
impl Drop for Store {fn drop(&mut self){unsafe{db_close(self.0)}}}
impl Store {
    pub fn open(file:&Path)->Result<Self> {
        let handle=unsafe{db_open(c(file.to_str().ok_or("Invalid database path")?).as_ptr())};
        if handle.is_null(){return Err("Cannot open the private history database")}
        Ok(Self(handle))
    }
    pub fn read(&self,history:bool)->Result<Value>{
        unsafe{
            let ptr=db_read(self.0,history as i32);
            if ptr.is_null(){return Err("Could not read package history")}
            let v=serde_json::from_slice(CStr::from_ptr(ptr).to_bytes());
            sqlite3_free(ptr.cast());
            v.map_err(|_|"Unreadable history")
        }
    }
    pub fn commit(&self,report:&mut Value)->Result<()> {
        if !unsafe{db_begin(self.0)}{return Err("History is busy")}
        let old=self.read(false)?;
        let previous:HashMap<_,_>=old["rows"].as_array().into_iter().flatten().map(|r|((s(r,"scope"),s(r,"name")),r)).collect();
        let raw=self.read(true)?;
        let mut prior:HashMap<(String,String),Vec<&Value>>=HashMap::new();
        for p in raw.as_array().ok_or("Bad history")?{
            prior.entry((s(p,"scope").to_string(),s(p,"name").to_string())).or_default().push(p);
        }
        let rows=report["rows"].as_array_mut().unwrap();
        for ((scope,name),old) in &previous{
            if *scope=="Config" && !rows.iter().any(|p|p["scope"]=="Config" && p["name"]==*name){
                let mut missing=(*old).clone();
                missing["version"]=json!("Removed");missing["digest"]=json!("");missing["files"]=json!("No longer present");
                missing["reasons"]=json!([]);missing["level"]=json!(0);missing["users"]=json!([]);missing["signature"]=json!("");
                flag(&mut missing,1,"Configuration item no longer found. Verify the removal.");
                rows.push(missing)
            }
        }
        for row in rows {
            let last=previous.get(&(s(row,"scope"),s(row,"name"))).copied();
            if row["scope"]=="Config" && previous.keys().any(|(scope,_)|*scope=="Config") && last.is_none(){flag(row,1,"New configuration item. Review its purpose.")}
            if let Some(prev)=last{
                if row["scope"]=="Pending" && row["version"]==prev["version"] && row["digest"]==prev["digest"] &&
                   s(row,"archive").starts_with("Not cached") && prev["verifiedAt"].is_u64(){
                    for k in ["verifiedAt","signer","fingerprint","recipe","builder","tagDigest","payload"]{
                        row[k]=prev[k].clone()
                    }
                    if row["before"]!=prev["before"]{row["payload"]=Value::Null}
                }
            }
            if let Some(prev)=last.filter(|old|row["digest"]==old["digest"] && row["recipe"]==old["recipe"] && row["tagDigest"].is_null() && digest(s(old,"tagDigest")) && old["recipe"]!=old["tagDigest"]){
                row["tagDigest"]=prev["tagDigest"].clone();
            }
            if digest(s(row,"tagDigest")) && row["tagDigest"]!=row["recipe"]{flag(row,2,"Tagged PKGBUILD differs from the signed build record. Check the source before approval.")}
            if s(row,"archive").starts_with("SHA-256,"){row["verifiedAt"]=json!(now())}

            let past=prior.get(&(s(row,"scope").to_string(),s(row,"name").to_string())).map(Vec::as_slice).unwrap_or(&[]);
            let id=identity(row);
            compare(row,&id,past);
            let fields=[c(s(row,"scope")),c(s(row,"name")),c(s(row,"version")),c(&id.to_string()),c(&row.to_string())];
            let args=fields.each_ref().map(|v|v.as_ptr());
            if !unsafe{db_store(self.0,args.as_ptr())}{return Err("History write failed")}
        }
        if !unsafe{db_finish(self.0,c(&report.to_string()).as_ptr())}{return Err("Report could not be saved")}
        Ok(())
    }
}
fn identity(p:&Value)->Value {
    json!({"repo":p["repo"],"source":p["source"],"digest":p["digest"],"packager":p["packager"],"base":p["base"]})
}
fn compare(p:&mut Value,id:&Value,past:&[&Value]){
    let version=s(p,"version").to_owned();
    let prev=past.iter().find(|r|r["version"]!=version || r["identity"]!=*id);
    if let Some(old)=prev {
        let last=s(old,"version");
        if last!=version {
            p["change"]=json!(format!("{last} → {version}"));
            if p["scope"]=="Config"{flag(p,1,if p["base"]=="Repository"{"Repository status changed."}else{"File permissions or presence changed."})}else if cmp(&version,last)<0{flag(p,2,"Version moved backwards. Check the reason for the rollback.")}
        }
        for (field,label) in [("source","Configured source"),("repo","Repository"),("packager","Packager"),("base","Source package")] {
            let a=s(&old["identity"],field);let b=s(id,field);
            if !a.is_empty() && !b.is_empty() && a!=b{flag(p,1,&format!("{label} changed from {a} to {b}."))}
        }
    }
    let hash=s(id,"digest");
    if p["scope"]=="Config"{if prev.is_some_and(|r|r["identity"]["digest"]!=id["digest"]){flag(p,1,"File changed since the previous revision. Review the change.")}}else if !hash.is_empty() && past.iter().any(|r|r["version"]==version && !s(&r["identity"],"digest").is_empty() && r["identity"]["digest"]!=hash){
        flag(p,2,"Different SHA-256 for a previously seen version. Verify the rebuild before trusting it.");
    }
    p["history"]=Value::Array(past.iter().filter(|r|r["version"]!=version || r["identity"]!=*id).take(5).map(|r|
        json!({"at":r["at"],"version":r["version"],"source":r["identity"]["source"],"repo":r["identity"]["repo"],"packager":r["identity"]["packager"],"base":r["identity"]["base"],"digest":r["identity"]["digest"]})).collect());
}

#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn track_versions_and_origins(){
        let db=Store::open(Path::new(":memory:")).unwrap();
        let check=|v:&str,src:&str,hash:&str|{
            let mut r=json!({"rows":[{"name":"example","scope":"Installed","version":v,"source":src,"digest":hash,"repo":"core","reasons":[],"level":0}]});
            db.commit(&mut r).unwrap();r["rows"][0].clone()
        };
        assert_eq!(check("1","a","1")["level"],0);
        assert_eq!(check("1","a","1")["level"],0);
        assert_eq!(db.read(true).unwrap().as_array().unwrap().len(),1);
        assert_eq!(check("2","a","2")["change"],"1 → 2");
        assert_eq!(check("2","b","2")["level"],1);
        assert_eq!(check("2","b","3")["level"],2);
        assert_eq!(check("2","b","3")["level"],2);
        assert_eq!(check("1","b","1")["level"],2);
        assert_eq!(db.read(true).unwrap().as_array().unwrap().len(),5);
    }
    #[test]fn recipe_evidence_is_tied_to_hash(){
        let db=Store::open(Path::new(":memory:")).unwrap();
        let mut report=json!({"rows":[{"scope":"Pending","name":"a","version":"1-1","digest":"b".repeat(64),"archive":"SHA-256, verified","recipe":"a".repeat(64),"tagDigest":"c".repeat(64),"level":0,"reasons":[]}]});
        db.commit(&mut report).unwrap();assert_eq!(report["rows"][0]["level"],2);
        let mut later=json!({"rows":[{"scope":"Pending","name":"a","version":"1-1","digest":"b".repeat(64),"archive":"Not cached","level":0,"reasons":[]}]});
        db.commit(&mut later).unwrap();assert_eq!(later["rows"][0]["level"],2);assert!(later["rows"][0]["verifiedAt"].is_number());
        let mut next=json!({"rows":[{"scope":"Pending","name":"a","version":"2-1","digest":"d".repeat(64),"archive":"Not cached","level":0,"reasons":[]}]});
        db.commit(&mut next).unwrap();assert!(next["rows"][0]["tagDigest"].is_null());assert!(next["rows"][0]["verifiedAt"].is_null());
    }
    #[test]fn removed_config(){
        let db=Store::open(Path::new(":memory:")).unwrap();
        let mut r=json!({"rows":[{"name":"example","scope":"Config","version":"File","digest":"1","reasons":[],"level":0}]});
        db.commit(&mut r).unwrap();
        let mut next=json!({"rows":[]});db.commit(&mut next).unwrap();
        assert_eq!(next["rows"][0]["version"],"Removed");
        assert_eq!(next["rows"][0]["level"],1);
    }
}
