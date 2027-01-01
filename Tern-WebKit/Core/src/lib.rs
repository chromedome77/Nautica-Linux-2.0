use serde::Serialize;
use std::{cell::RefCell, collections::VecDeque};
use unicode_general_category::{get_general_category, GeneralCategory};
use url::Url;

thread_local! {static ENGINE:RefCell<Option<String>>=const {RefCell::new(None)};}

/// "https://host/path?q=%s". Anything else is refused and the one before stays.
fn engine(template: &str) -> Option<()> {
    if template.matches("%s").count()!=1 || Url::parse(&template.replace("%s","a")).ok()?.scheme()!="https" {return None}
    ENGINE.set(Some(template.into()));
    Some(())
}
fn search(words: &str, reader: bool) -> Option<String> {
    if words.is_empty() { return None; }
    if !reader && let Some(template)=ENGINE.with_borrow(Clone::clone) {
        let mut q=Url::parse("https://a/").ok()?;
        q.query_pairs_mut().append_pair("q",words);
        return Some(template.replace("%s",&q.query()?[2..].replace('+',"%20")))
    }
    let mut url = Url::parse(if reader { "https://html.duckduckgo.com/html/" } else { "https://www.google.com/search" }).ok()?;
    url.query_pairs_mut().append_pair("q", words);
    Some(url.as_str().replace('+', "%20"))
}

// Only a deliberate search can send an ambiguous address, local path or login to Google.
pub fn address(raw: &str, typed: bool) -> Option<String> {
    resolve(raw, typed, false)
}
fn resolve(raw: &str, typed: bool, reader: bool) -> Option<String> {
    if raw.len() > 8192 || raw.chars().any(|c| c.is_control() || get_general_category(c) == GeneralCategory::Format) {return None}
    let input = if typed {raw.trim()} else {raw};
    if typed && let Some(query) = input.strip_prefix('?') {return search(query.trim(), reader)}
    if input.starts_with(['/', '~']) || input.contains('\\') {return None}
    let explicit = input.get(..8).is_some_and(|p| p.eq_ignore_ascii_case("https://"));
    if !typed && !explicit {return None}
    let rest = if explicit {&input[8..]} else {input};
    let authority = rest.split(['/','?','#']).next()?;
    let word = rest.split_whitespace().next()?;
    if !explicit && !word.contains([':', '/']) && !word.starts_with(['[','.']) &&
        !word.eq_ignore_ascii_case("localhost") && !rest.contains("://") && !rest.contains('@') &&
        (word.len() < rest.len() || (!word.contains('.') && (!word.contains('?') || word.ends_with('?')))) {
        return search(input, reader)
    }
    if authority.is_empty() || authority.contains(['@','%']) || authority.ends_with(':') ||
        rest.chars().any(char::is_whitespace) {return None}
    let parsed = Url::parse(&format!("https://{rest}")).ok()?;
    let host = parsed.host_str()?;
    if parsed.port() == Some(0) || !parsed.username().is_empty() || parsed.password().is_some() ||
        host.starts_with('.') || host.contains("..") || (!host.contains('.') && host!="localhost" && !host.starts_with('[')) {return None}
    Some(parsed.into())
}

#[derive(Serialize)]
struct Session {
    ids: Vec<u64>,
    active: usize,
    #[serde(skip)]
    serial: u64,
    #[serde(skip)]
    closed: VecDeque<String>,
}

impl Session {
    fn new() -> Self {Self {ids:vec![1],active:0,serial:1,closed:VecDeque::new()}}
    fn change(&mut self, op:u32, id:u64, last:&str) -> Option<Vec<u8>> {
        let mut restored=None;
        match op {
            2 => (),
            3 | 4 | 7 => {
                if self.ids.len()>=128 {return None}
                if op==7 {restored=Some(self.closed.pop_back()?)}
                self.serial+=1;
                if op!=4 {self.active=self.ids.len()}
                self.ids.push(self.serial);
            }
            5 => self.active=self.ids.iter().position(|x| *x==id)?,
            6 => {
                let at=self.ids.iter().position(|x| *x==id)?;
                if self.ids.len()==1 {return None}
                if let Some(url)=address(last,false) {
                    if self.closed.len()==12 {self.closed.pop_front();}
                    self.closed.push_back(url)
                }
                self.ids.remove(at);
                if at<self.active || self.active==self.ids.len() {self.active-=1}
            }
            10 => { // to the place in last
                let (from,to)=(self.ids.iter().position(|x| *x==id)?,last.parse::<usize>().ok()?);
                if to>=self.ids.len() {return None}
                let shown=self.ids[self.active];
                let tab=self.ids.remove(from);
                self.ids.insert(to,tab);
                self.active=self.ids.iter().position(|x| *x==shown)?;
            }
            _ => return None,
        }
        serde_json::to_vec(&(self,restored)).ok()
    }
}

thread_local! {static SESSION:RefCell<Session>=RefCell::new(Session::new());}

/// One main-thread session. Both buffers are owned by Swift and live only for this call.
/// # Safety
/// Input and output must be disjoint and valid for len and cap bytes respectively.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tern_core_v1(op:u32,id:u64,src:*const u8,len:usize,dst:*mut u8,cap:usize)->usize {
    if src.is_null() || dst.is_null() || len>8192 || cap<65536 {return 0}
    let Ok(text)=std::str::from_utf8(unsafe {std::slice::from_raw_parts(src,len)}) else {return 0};
    let result=match op {
        0 | 1 | 8 => resolve(text,op!=1,op==8).map(String::into_bytes),
        9 => engine(text).map(|()| b"ok".to_vec()),
        _ => SESSION.with_borrow_mut(|s| s.change(op,id,text)),
    };
    let Some(bytes)=result else {return 0};
    if bytes.len()>cap {return 0}
    unsafe {std::ptr::copy_nonoverlapping(bytes.as_ptr(),dst,bytes.len())};
    bytes.len()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn address_or_explicit_search() {
        for s in ["https://example.org:0","a.b:65536","http://host","//example.org","file:///tmp/test",
                  "https://@elsewhere.net","user:pw@host","~/.config","example.org/path name",
                  "data:text/html,hello there","github.com\u{202e}x","https://%65xample.org","example.org\n"] {
            assert_eq!(address(s,true),None,"{s}");
        }
        assert_eq!(address("bücher.example/茶",true).as_deref(),Some("https://xn--bcher-kva.example/%E8%8C%B6"));
        assert_eq!(address("? C++ & tea",true).as_deref(),Some("https://www.google.com/search?q=C%2B%2B%20%26%20tea"));
        assert_eq!(address("https://[::1]:444",true).as_deref(),Some("https://[::1]:444/"));
        assert_eq!(address("search",false),None);
        assert_eq!(resolve("C++ & tea",true,true).as_deref(),Some("https://html.duckduckgo.com/html/?q=C%2B%2B%20%26%20tea"));
        assert_eq!(resolve("example.org",true,true),address("example.org",true));
        assert_eq!(address(&"a".repeat(8193),true),None);
    }
    #[test]
    fn late_closes_and_background_tabs_preserve_selection() {
        let mut s=Session::new();
        s.change(3,0,"").unwrap(); s.change(4,0,"").unwrap();
        assert_eq!(s.ids[s.active],2);
        s.change(6,1,"https://example.org/").unwrap();
        assert_eq!(s.ids[s.active],2);
        assert!(s.change(6,1,"").is_none());
        s.change(5,3,"").unwrap();
        s.change(6,3,"file:///doc").unwrap();
        assert_eq!(s.ids[s.active],2);
        assert!(s.change(6,2,"").is_none());
        s.change(7,0,"").unwrap();
        assert_eq!(s.ids[s.active],4);
        assert!(s.change(7,0,"").is_none());
    }
    #[test]
    fn search_engine_and_moving_tabs() {
        for bad in ["http://a.b/?q=%s","https://a.b/","https://a.b/%s/%s","javascript:%s"] {assert!(engine(bad).is_none(),"{bad}");}
        engine("https://duckduckgo.com/?q=%s").unwrap();
        assert_eq!(address("C++ & tea",true).as_deref(),Some("https://duckduckgo.com/?q=C%2B%2B%20%26%20tea"));
        assert_eq!(resolve("tea",true,true).as_deref(),Some("https://html.duckduckgo.com/html/?q=tea"));
        ENGINE.set(None);
        let mut s=Session::new();
        s.change(3,0,"").unwrap(); s.change(3,0,"").unwrap();
        s.change(10,3,"0").unwrap();
        assert_eq!((s.ids.clone(),s.active),(vec![3,1,2],0));
        s.change(10,1,"2").unwrap();
        assert_eq!((s.ids.clone(),s.active),(vec![3,2,1],0));
        assert!(s.change(10,1,"3").is_none() && s.change(10,9,"0").is_none());
    }
    #[test]
    fn memory_is_bounded() {
        let mut s=Session::new();
        for _ in 0..127 {s.change(3,0,"").unwrap();}
        assert!(s.change(4,0,"").is_none());
        for id in 1..128 {s.change(6,id,"https://example.org").unwrap();}
        assert_eq!(s.closed.len(),12);
        assert_eq!(s.ids[s.active],128);
    }
}
