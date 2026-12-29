use super::*;
use std::collections::{VecDeque,BTreeSet};

fn launcher(raw:&str)->Option<String>{
    let section=raw.lines().skip_while(|l|l.trim()!="[Desktop Entry]").skip(1).take_while(|l|!l.starts_with('['));
    let fields:HashMap<_,_>=section.filter_map(|l|l.trim().split_once('=')).collect();
    if fields.get("Type")!=Some(&"Application") || ["NoDisplay","Hidden"].iter().any(|k|fields.get(k)==Some(&"true")){return None}
    Some(clean(fields.get("Name")?)).filter(|s|!s.is_empty())
}
fn apps(name:&str,version:&str)->BTreeSet<String>{
    let mut titles=BTreeSet::new();
    if !token(name)|| !token(version){return titles}
    if let Ok(files)=fs::read_to_string(Path::new(LOCAL).join(format!("{name}-{version}/files"))){
        for path in files.lines().filter(|l|l.strip_prefix("usr/share/applications/").is_some_and(|f|token(f) && f.ends_with(".desktop"))){
            let file=Path::new("/").join(path);
            if file.symlink_metadata().is_ok_and(|f|f.is_file() && f.len()<512<<10){
                if let Some(title)=fs::read_to_string(file).ok().and_then(|s|launcher(&s)){titles.insert(title);}
            }
        }
    }
    titles
}
// Each edge points from a prerequisite to one consumer. Keep a single shortest path per package.
fn paths<'a>(root:&'a str,usage:&HashMap<&str,dependencies::Usage<'a>>,affected:&BTreeSet<&str>)->HashMap<&'a str,Vec<&'a str>>{
    let mut routes=HashMap::from([(root,vec![root])]);
    let mut queue=VecDeque::from([root]);
    while let Some(next)=queue.pop_front(){
        if let Some(u)=usage.get(next){
            for &user in &u.required{
                if affected.contains(user) && !routes.contains_key(user){
                    let mut route=routes[next].clone();route.push(user);
                    routes.insert(user,route);queue.push_back(user);
                }
            }
        }
    }
    routes
}
pub fn preview(name:&str,version:&str)->Result<Value>{
    if !token(name)|| !token(version){return Err("Invalid target")}
    let inventory=query(PAC,&["-Q"])?;
    let versions:HashMap<_,_>=inventory.lines().filter_map(|l|l.split_once(' ')).collect();
    if versions.get(name)!=Some(&version){return Err("Package changed. Run Check Now.")}
    let info=query(PAC,&["-Qi"])?;
    let usage=dependencies::usage(&info)?;
    // Always request print-only output. There is no mutating removal command.
    let plan=query(PAC,&["--print","--remove","--cascade","--print-format","%n","--",name])?;
    let affected:BTreeSet<_>=plan.lines().collect();
    if !affected.contains(name) || !affected.iter().all(|p|versions.contains_key(p) && usage.contains_key(p)){return Err("Incomplete impact preview")}
    let routes=paths(name,&usage,&affected);
    let mut direct=vec![];let mut indirect=vec![];let mut optional=std::collections::BTreeMap::<&str,Vec<&str>>::new();let mut critical=vec![];
    for &package in &affected{
        if matches!(package,"gdm"|"greetd"|"pacifickit-login"|"pacific-native"|"pacific-shell"|"sddm"|"lightdm"|"gnome-session"|"gnome-shell"|"systemd"|"glibc"|"pacman"|"bash"|"networkmanager"|"linux"|"linux-lts"|"grub"|"sudo"|"polkit"|"dbus"|"systemd-boot"){
            critical.push(package);
        }
        for &opt in &usage[package].optional{if !affected.contains(opt){optional.entry(opt).or_default().push(package);}}
        let route=routes.get(package);
        for title in apps(package,versions[package]){
            let q=if route.is_some_and(|r|r.len()<=2){&mut direct}else{&mut indirect};
            q.push(json!({"app":title,"package":package,"via":route.map(|r|r.join(" → ")).unwrap_or_else(||package.to_owned())}));
        }
    }
    let optional:Vec<_>=optional.into_iter().map(|(p,uses)|format!("{p}  ·  optional use of {}",uses.join(", "))).collect();
    if query(PAC,&["-Q"])?!=inventory || Path::new("/var/lib/pacman/db.lck").exists(){return Err("Pacman is busy or packages changed. Refresh and retry.")}
    Ok(json!({"affected":affected,"direct":direct,"indirect":indirect,"optional":optional,"critical":critical,"at":now()}))
}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn exclude_hidden_and_actions(){
        let text="[Desktop Entry]\nType=Application\nName=Player\n[Desktop Action Play]\nName=Start";
        assert_eq!(launcher(text).unwrap(),"Player");
        assert!(launcher(&text.replace("Type=", "NoDisplay=true\nType=")).is_none());
        assert!(launcher(&text.replace("Application","Link")).is_none());
    }
    #[test]fn shortest_path_skips_cycles_optional_and_alternatives(){
        let raw=["lib:bridge app alternative","bridge:app indirect","app:lib","indirect:None"].map(|l|{
            let (n,users)=l.split_once(':').unwrap();format!("Name : {n}\nRequired By : {users}\nOptional For : addon")
        }).join("\n\n");
        let usage=dependencies::usage(&raw).unwrap();
        let paths=paths("lib",&usage,&BTreeSet::from(["lib","bridge","app","indirect"]));
        assert_eq!(paths.len(),4);assert_eq!(paths["app"],["lib","app"]);assert_eq!(paths["indirect"],["lib","bridge","indirect"]);
    }
}
