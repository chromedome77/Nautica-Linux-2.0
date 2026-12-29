use scraper::{ElementRef, Html, Selector};
use serde::Serialize;
use std::{io::{self, Read}, time::{Duration, Instant}};
use tern_core::address;
use url::Url;

#[derive(Serialize, Debug)]
struct Block {
    text: String,
    heading: bool,
    href: Option<String>,
}

#[derive(Serialize)]
struct Page {
    title: String,
    url: String,
    blocks: Vec<Block>,
}

fn clean(s: &str, max: usize) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ").chars()
        .filter(|c| !c.is_control() && unicode_general_category::get_general_category(*c) != unicode_general_category::GeneralCategory::Format)
        .take(max).collect()
}

fn link(base: &Url, path: &str) -> Option<String> {
    if path.trim().is_empty() || path.starts_with('#') || path.len() > 8192 { return None }
    let resolved=base.join(path).ok()?;
    if base.host_str()==Some("html.duckduckgo.com") && resolved.host_str()==Some("duckduckgo.com") &&
        resolved.path()=="/l/" && let Some((_,target))=resolved.query_pairs().find(|(key,_)| key=="uddg") {
        return address(&target,false)
    }
    address(resolved.as_str(),false)
}

fn render(url: Url, source: &str) -> Page {
    let doc = Html::parse_document(source);
    let title = doc.select(&Selector::parse("title").unwrap()).next()
        .map(|t| clean(&t.text().collect::<String>(), 150)).filter(|s| !s.is_empty())
        .unwrap_or_else(|| url.host_str().unwrap_or_default().into());
    let mut blocks: Vec<Block> = Vec::new();
    let search = url.host_str()==Some("html.duckduckgo.com");
    let mut previous = None;
    let mut remaining = 48000;
    // Walk text once, bounding both ancestor work and the number of SwiftUI controls.
    'next: for node in doc.tree.root().descendants() {
        if blocks.len() == 240 || remaining == 0 {break}
        let Some(raw) = node.value().as_text() else {continue};
        let text = clean(raw, remaining.min(3000));
        if text.is_empty() {continue}
        let mut heading = false;
        let mut href = None;
        let mut group = None;
        for (depth,parent) in node.ancestors().filter_map(ElementRef::wrap).enumerate() {
            if depth >= 64 || parent.attr("hidden").is_some() || parent.attr("aria-hidden")==Some("true") {continue 'next}
            let name = parent.value().name();
            match name {
                "head"|"noscript"|"script"|"style"|"template"|"svg"|"iframe"|"object"|"form"|"button"|"select" => continue 'next,
                "a" => {
                    if search && parent.value().classes().any(|name| name=="result__url") {continue 'next}
                    if !search || !parent.value().classes().any(|name| name=="result__snippet") {
                        href = parent.attr("href").and_then(|p| link(&url, p));
                    }
                    group=Some(parent.id())
                },
                "h1"|"h2"|"h3"|"h4"|"h5"|"h6" => heading = true,
                _ => (),
            }
            if group.is_none() && matches!(name, "p"|"div"|"li"|"td"|"th"|"pre"|"header"|"section"|"h1"|"h2"|"h3"|"h4"|"h5"|"h6") {
                group=Some(parent.id());
            }
        }
        remaining=remaining.saturating_sub(text.len());
        if let Some(last)=blocks.last_mut() && group.is_some() && group==previous && last.heading==heading &&
            last.href==href && last.text.len()+text.len()<3000 {
            last.text.push(' ');last.text.push_str(&text);
        } else {
            blocks.push(Block{text,heading,href});
        }
        previous=group;
    }
    Page{title,url:url.into(),blocks}
}

fn read_page(input:&str)->Option<Page> {
    let mut url=Url::parse(&address(input,false)?).ok()?;
    let until=Instant::now()+Duration::from_secs(15);
    for _ in 0..6 {
        let agent:ureq::Agent=ureq::Agent::config_builder().https_only(true).max_redirects(0)
            .timeout_global(Some(until.checked_duration_since(Instant::now())?)).build().into();
        let mut response=agent.get(url.as_str()).header("Accept","text/html, text/plain").call().ok()?;
        if response.status().is_redirection() {
            let next=response.headers().get("location")?.to_str().ok()?;
            url=Url::parse(&link(&url,next)?).ok()?;
            continue
        }
        let plain=match response.body().mime_type()? {
            "text/html"|"application/xhtml+xml"=>false, "text/plain"=>true, _=>return None,
        };
        let text=response.body_mut().with_config().limit(2*1024*1024).read_to_string().ok()?;
        if plain {
            return Some(Page {title:url.host_str()?.into(),url:url.into(),blocks:vec![Block{
                text:text.chars().take(48000).collect(),heading:false,href:None}]})
        }
        return Some(render(url,&text))
    }
    None
}

fn snapshot(input: &str) -> Option<Page> {
    let (url, source) = input.split_once('\n')?;
    if source.len()>2*1024*1024 {return None}
    Some(render(Url::parse(&address(url,false)?).ok()?, source))
}

fn main() {
    let mut input=String::new();
    let local=std::env::args().nth(1).as_deref()==Some("--snapshot");
    let limit=if local {8193+2*1024*1024} else {8192};
    if io::stdin().take(limit+1).read_to_string(&mut input).is_ok() && input.len()<=limit as usize
        && let Some(page) = (if local {snapshot(&input)} else {read_page(&input)}) {
        let _=serde_json::to_writer(io::stdout(), &page);
    } else {std::process::exit(1)}
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn safe_links_only_no_scripts_or_forms() {
        let base=Url::parse("https://example.org/a/").unwrap();
        for bad in ["file:///tmp/page","http://example.org","javascript:alert(1)","https://user:pass@example.org","#anchor"] {
            assert!(link(&base,bad).is_none())
        }
        let page=render(base,"<title>A &amp; B</title><h1>Welcome</h1><p>A <b>test</b></p><a href='../more'>Go</a><script>bad()</script><p hidden>secret</p><form>Form</form>");
        assert_eq!(page.title,"A & B");
        assert_eq!(page.blocks.len(),3);
        assert!(page.blocks[0].heading);
        assert_eq!(page.blocks[1].text,"A test");
        assert_eq!(page.blocks[2].href.as_deref(),Some("https://example.org/more"));
    }
    #[test]
    fn search_result_has_one_direct_https_link() {
        let base=Url::parse("https://html.duckduckgo.com/html/").unwrap();
        let page=render(base, r#"<a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.org">Example</a>
           <a class="result__url" href="https://example.org">Duplicate</a>
           <a class="result__snippet" href="https://example.org">Description</a>
           <a href="//duckduckgo.com/l/?uddg=file%3A%2F%2F%2Fetc">Blocked</a>"#);
        assert_eq!(page.blocks.len(),3);
        assert_eq!(page.blocks[0].href.as_deref(),Some("https://example.org/"));
        assert!(page.blocks[1..].iter().all(|b| b.href.is_none()))
    }
    #[test]
    fn snapshot_is_local_and_uses_real_page_origin() {
        let page=snapshot("https://example.org/news/\n<article><a href='story'>Loaded by JavaScript</a></article>").unwrap();
        assert_eq!(page.blocks[0].href.as_deref(),Some("https://example.org/news/story"));
        assert!(snapshot("file:///tmp/page\n<p>text</p>").is_none());
        assert!(snapshot(&format!("https://example.org/\n{}", "a".repeat(2*1024*1024+1))).is_none());
    }
    #[test]
    fn document_limits() {
        let page=render(Url::parse("https://example.org").unwrap(),&"<p>test</p>".repeat(1000));
        assert_eq!(page.blocks.len(),240)
    }
}
