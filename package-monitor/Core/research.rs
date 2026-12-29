use super::*;
const TRACKER:&str="https://security.archlinux.org/issues/all.json";
const CISA:&str="https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json";
const KEV_MIRROR:&str="https://raw.githubusercontent.com/cisagov/kev-data/develop/known_exploited_vulnerabilities.json";
const NEWS:&str="https://archlinux.org/feeds/news/";
unsafe extern "C"{fn headlines(data:*const u8,len:i32,out:*mut u8,cap:usize)->i32;}
pub(super) fn get(url:&str,limit:usize)->Option<Vec<u8>>{
    let output=command("/usr/bin/curl").args(["-q","--fail","--proto","=https","--silent","--connect-timeout","6","--max-time","25","--max-filesize",&limit.to_string(),"--write-out","%{http_code}",url]).output().ok()?;
    if !output.status.success(){return None}
    let mut bytes=output.stdout;
    if !bytes.ends_with(b"200") || bytes.len()>limit+3{return None}
    bytes.truncate(bytes.len()-3);
    Some(bytes)
}
pub(super) fn verify(dir:&Path,m:&Meta,name:&str,p:&mut Value)->(&'static str,i32) {
    // Only first-party mirror paths from a new HTTPS index, never an arbitrary package URL.
    if !stable(&m.repo) || m.file!=format!("{}-{}-{}.pkg.tar.zst",name,m.version,m.arch) || m.size>256<<20 {
        return ("Unsupported archive path or size",1);
    }
    let url=format!("{MIRROR}/{}/os/x86_64/{}",m.repo,m.file);
    let Some(data)=get(&url,m.size as usize+1)else{return ("Download unavailable. Archive not verified",1)};
    if data.len()!=m.size as usize{return ("Archive size mismatch",2)}
    let path=dir.join(format!("verify-{}.pkg.tar.zst",std::process::id()));
    let Ok(mut f)=fs::File::create_new(&path)else{return ("Cannot stage verification",1)};
    let result=if f.write_all(&data).is_ok(){drop(f);signature(&path,m,name,p)}else{("Cannot stage verification",1)};
    let _=fs::remove_file(path);
    result
}
fn cve(id:&str)->bool{
    let Some((year,n))=id.strip_prefix("CVE-").and_then(|v|v.split_once('-'))else{return false};
    year.len()==4 && (4..=12).contains(&n.len()) && year.bytes().chain(n.bytes()).all(|b|b.is_ascii_digit())
}
fn field<'a>(v:&'a Value,k:&str)->Option<&'a str>{v.get(k)?.as_str().filter(|x|!x.is_empty()&&!x.contains('\0'))}
fn parse_arch(data:&[u8])->Option<HashMap<String,Vec<Value>>>{
    let json:Value=serde_json::from_slice(data).ok()?;
    let mut groups:HashMap<String,Vec<Value>>=HashMap::new();
    for g in json.as_array()?{
        field(g,"name")?;field(g,"status")?;field(g,"severity")?;
        let affected=field(g,"affected")?;
        if !token(affected) || !g["fixed"].is_null() && !token(field(g,"fixed")?){return None}
        g["issues"].as_array()?;
        for p in g["packages"].as_array()?{
            let pkg=p.as_str()?;
            if !token(pkg){return None}
            groups.entry(pkg.to_owned()).or_default().push(g.clone());
        }
    }
    (!groups.is_empty()).then_some(groups)
}
struct Kev{ids:HashSet<String>,products:HashMap<String,Vec<String>>,date:String}
fn parse_kev(data:&[u8])->Option<Kev>{
    let raw:Value=serde_json::from_slice(data).ok()?;
    let list=raw["vulnerabilities"].as_array()?;
    if list.is_empty() || raw["count"].as_u64()?!=list.len() as u64{return None}
    let mut kev=Kev{ids:HashSet::new(),products:HashMap::new(),date:clean(field(&raw,"catalogVersion")?)};
    for v in list {
        let id=field(v,"cveID")?;
        if !cve(id) || !kev.ids.insert(id.to_owned()){return None}
        let product=field(v,"product")?.to_ascii_lowercase();
        if product.len()>=4{kev.products.entry(product).or_default().push(id.into());}
    }
    Some(kev)
}
fn news(data:&[u8])->Option<Vec<String>>{
    let mut out=vec![0;65536];
    let n=unsafe{headlines(data.as_ptr(),data.len().try_into().ok()?,out.as_mut_ptr(),out.len())};
    if n<=0{return None}
    Some(std::str::from_utf8(&out[..n as usize]).ok()?.lines().map(clean).collect())
}
pub struct Feeds{groups:Option<HashMap<String,Vec<Value>>>,kev:Option<Kev>,news:Option<Vec<String>>}
impl Feeds{
    pub fn load()->Self{
        let a=thread::spawn(||get(TRACKER,8<<20).and_then(|d|parse_arch(&d)));
        let k=thread::spawn(||[CISA,KEV_MIRROR].iter().find_map(|url|get(url,16<<20).and_then(|d|parse_kev(&d))));
        let n=get(NEWS,2<<20).and_then(|d|news(&d));
        Self{groups:a.join().unwrap_or(None),kev:k.join().unwrap_or(None),news:n}
    }
    pub fn status(&self)->Value {
        json!({"arch":self.groups.is_some(),"kev":self.kev.as_ref().map_or("",|k|&k.date),"news":self.news.clone().unwrap_or_default()})
    }
    pub fn assess(&self,p:&mut Value){
        let (name,base,version,old)=(s(p,"name").to_owned(),s(p,"base").to_owned(),s(p,"version").to_owned(),s(p,"before").to_owned());
        let mut seen=HashSet::new();
        let mut alerts=vec![];
        if let Some(index)=&self.groups{
            for key in [&name,&base]{
                for g in index.get(key).into_iter().flatten(){
                    if !seen.insert(s(g,"name")) || s(g,"status").eq_ignore_ascii_case("Not affected"){continue}
                    let fixed=s(g,"fixed");let affected=s(g,"affected");
                    let solved=!fixed.is_empty() && cmp(&version,fixed)>=0;
                    if solved && (old.is_empty() || cmp(&old,fixed)>=0){continue}
                    let exact=key==&name && version==affected && s(g,"status")!="Unknown";
                    let ids:Vec<_>=g["issues"].as_array().unwrap().iter().filter_map(|x|x.as_str().filter(|id|cve(id))).collect();
                    let exploited=ids.iter().any(|id|self.kev.as_ref().is_some_and(|k|k.ids.contains(*id)));
                    let state=if solved{"Reaches fixed version"}else if exact{"Listed affected version"}else if fixed.is_empty(){"No listed fix. Check applicability"}else{"Below listed fix. Check applicability"};
                    let title=format!("{} · {} · {}{}",clean(s(g,"name")),clean(s(g,"severity")),state,if fixed.is_empty(){String::new()}else{format!(" {fixed}")});
                    if !solved{flag(p,if exact && (exploited||matches!(s(g,"severity"),"Critical"|"High")){2}else{1},&title)}
                    for id in ids{
                        let kev=self.kev.as_ref().is_some_and(|k|k.ids.contains(id));
                        alerts.push(json!({"id":id,"title":title,"kev":kev,"possible":!exact && !solved,"fixed":solved}));
                    }
                }
            }
        }
        if let Some(k)=&self.kev{
            for key in [&name,&base]{
                for id in k.products.get(&key.to_lowercase()).into_iter().flatten(){
                    if alerts.iter().any(|a|a["id"]==*id){continue}
                    let already_fixed=self.groups.as_ref().is_some_and(|idx|idx.get(&name).into_iter().flatten().any(|g|
                        g["issues"].as_array().is_some_and(|ids|ids.iter().any(|v|v==id)) && !s(g,"fixed").is_empty() && cmp(&version,s(g,"fixed"))>=0));
                    if already_fixed{continue}
                    alerts.push(json!({"id":id,"title":"CISA product name only. Vendor and version unconfirmed.","kev":true,"possible":true,"fixed":false}));
                }
            }
        }
        alerts.sort_by_key(|a|(a["fixed"]==true,a["possible"]==true,a["kev"]!=true));
        p["alerts"]=json!(alerts);
        if let Some(titles)=&self.news{
            for title in titles{
                if title.to_ascii_lowercase().split(|x:char|!x.is_ascii_alphanumeric() && !"-_+.".contains(x))
                    .any(|t|t.len()>=3 && !matches!(t,"which"|"code"|"linux"|"file"|"time"|"less"|"make"|"test"|"find") && (t==name || t==base)){
                    p["news"].as_array_mut().unwrap().push(json!(title));
                    flag(p,1,"Arch news mentions this package. Review the notice.");
                }
            }
        }
    }
}
pub fn mirror(dir:&Path,repos:&HashMap<String,Repo>)->Option<HashMap<String,Meta>>{
    if repos.is_empty() || !repos.keys().all(|s|stable(s)){return None}
    let scratch=dir.join(format!("check-{}-{}",std::process::id(),now()));
    fs::create_dir(&scratch).ok()?;
    let result=(||{
        let sync=scratch.join("sync");
        fs::create_dir(&sync).ok()?;
        std::os::unix::fs::symlink(LOCAL,scratch.join("local")).ok()?;
        for repo in repos.keys(){
            let data=get(&format!("{MIRROR}/{repo}/os/x86_64/{repo}.db"),32<<20)?;
            if data.len()<1024{return None}
            fs::write(sync.join(format!("{repo}.db")),data).ok()?;
        }
        parse(&query(PAC,&["--dbpath",scratch.to_str()?,"-Sup","--print-format",FMT]).ok()?).ok()
    })();
    let _=fs::remove_dir_all(scratch);
    result
}

#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn bad_feeds(){
        assert!(parse_arch(b"[]").is_none());assert!(parse_kev(br#"{"count":1,"vulnerabilities":[]}"#).is_none());
        assert!(news(b"<!DOCTYPE rss><rss><channel><item><title>bad</title></item></channel></rss>").is_none());
        assert_eq!(news(b"<rss><channel><item><title>Arch &amp; Linux</title></item></channel></rss>").unwrap(),["Arch & Linux"]);
    }
    #[test]fn kev_and_versions(){
        let f=Feeds{groups:parse_arch(br#"[{"name":"AVG-100","status":"Fixed","severity":"High","affected":"2.0-1","fixed":"2.0-3","packages":["example"],"issues":["CVE-2025-1234"]}]"#),
            kev:parse_kev(br#"{"count":1,"catalogVersion":"2026.12.01","vulnerabilities":[{"product":"example","cveID":"CVE-2025-1234"}]}"#),news:None};
        let mut p=json!({"name":"example","version":"2.0-1","reasons":[]});
        f.assess(&mut p);assert_eq!(p["level"],2);assert_eq!(p["alerts"][0]["kev"],true);
        p["version"]=json!("2.0-3");p["before"]=json!("2.0-1");p["level"]=json!(0);f.assess(&mut p);
        assert_eq!(p["alerts"][0]["fixed"],true);assert_eq!(p["level"],0);
        p["before"]=json!("");f.assess(&mut p);assert_eq!(p["alerts"],json!([]));
        p["name"]=json!("other");p["base"]=json!("example");p["version"]=json!("2.0-1");f.assess(&mut p);
        assert_eq!(p["alerts"][0]["possible"],true);
    }
}

pub fn mirror_directory()->Option<HashSet<String>>{
    let raw=get("https://archlinux.org/mirrors/status/json/",4<<20)?;
    let body:Value=serde_json::from_slice(&raw).ok()?;
    let hosts:HashSet<_>=body["urls"].as_array()?.iter().filter(|m|m["active"]==true && m["protocol"]=="https")
        .map(|m|host(s(m,"url"))).filter(|h|h.starts_with("https://")).collect();
    (!hosts.is_empty()).then_some(hosts)
}
pub fn compare_mirrors(row:&mut Value,directory:Option<&HashSet<String>>){
    if row["base"]!="Repository" || row["version"]!="Policy" || !stable(s(row,"repo")){return}
    let Some(list)=directory else{row["directory"]=json!("Arch mirror directory unavailable");return};
    let Some(urls)=row["users"].as_array() else{return};
    let count=urls.len();
    let listed=urls.iter().filter(|u|u.as_str().is_some_and(|h|list.contains(h))).count();
    row["directory"]=json!(format!("{listed} of {count} mirror hosts listed by Arch"));
    if listed<count{flag(row,1,"One or more configured hosts are absent from the active Arch HTTPS mirror directory. Check private mirrors and recent changes.")}
}
#[cfg(test)]mod directory_tests{
    use super::*;
    #[test]fn check_exact_mirror_hosts(){
        let mut p=json!({"base":"Repository","version":"Policy","repo":"extra","users":["https://example.test","https://example.test.invalid"],"reasons":[]});
        compare_mirrors(&mut p,Some(&HashSet::from(["https://example.test".into()])));
        assert_eq!(p["level"],1);assert_eq!(p["directory"],"1 of 2 mirror hosts listed by Arch");
    }
}
