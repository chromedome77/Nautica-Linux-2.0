// The article of a page without what is around it. With true it is shown over the page, with false it goes away, with null its words come back.
(show => {
  const old = document.getElementById("pacific-reader");
  if (show === false) { old?.remove(); document.documentElement.style.overflow = ""; return false; }
  const links = e => [...e.querySelectorAll("a")].reduce((n, a) => n + a.textContent.length, 0);
  const scores = new Map();
  for (const p of document.querySelectorAll("p, pre, blockquote")) {
    if (p.closest("#pacific-reader, nav, footer, aside, form")) continue;
    const text = p.textContent.trim().length;
    if (text < 40) continue;
    const worth = text * (1 - Math.min(1, links(p) / text));
    for (let e = p.parentElement, part = 1; e && part > .2; e = e.parentElement, part /= 2) scores.set(e, (scores.get(e) || 0) + worth * part);
  }
  let best = document.querySelector("article") || document.body, most = (scores.get(best) || 0) * 1.1;
  for (const [e, s] of scores) if (s > most) { best = e; most = s; }
  const keep = {H1: 1, H2: 1, H3: 1, H4: 1, P: 1, UL: 1, OL: 1, LI: 1, A: 1, B: 1, STRONG: 1, I: 1, EM: 1, CODE: 1, PRE: 1, BLOCKQUOTE: 1, IMG: 1, FIGURE: 1, FIGCAPTION: 1, TABLE: 1, THEAD: 1, TBODY: 1, TR: 1, TD: 1, TH: 1, BR: 1, HR: 1, SUB: 1, SUP: 1, MARK: 1, CITE: 1, DL: 1, DT: 1, DD: 1, SMALL: 1, TIME: 1, SPAN: 0, DIV: 0, SECTION: 0, ARTICLE: 0, MAIN: 0, PICTURE: 0, HEADER: 0, U: 1, S: 1, Q: 1, KBD: 1, VAR: 1};
  const copy = (from, to) => {
    for (const n of from.childNodes) {
      if (n.nodeType === 3) { to.append(n.data); continue; }
      if (n.nodeType !== 1 || !(n.tagName in keep)) continue;
      const look = getComputedStyle(n);
      if (look.display === "none" || look.visibility === "hidden" || n.getAttribute("aria-hidden") === "true" || /\b(share|social|promo|related|newsletter|advert|comments?)\b/i.test(n.className + " " + n.id)) continue;
      if (!keep[n.tagName]) { copy(n, to); continue; }
      const e = document.createElement(n.tagName);
      if (n.tagName === "A" && /^https?:/.test(n.href)) e.href = n.href;
      if (n.tagName === "IMG") { const s = n.currentSrc || n.src; if (!s || n.naturalWidth < 120) continue; e.src = s; e.alt = n.alt; }
      copy(n, e);
      if (e.tagName === "IMG" || e.textContent.trim() || e.querySelector("img")) to.append(e);
    }
  };
  const body = document.createElement("div");
  copy(best, body);
  const name = (document.querySelector("h1")?.textContent || document.title).trim();
  if (show === null) return name + "\n\n" + body.textContent.replace(/[ \t]+/g, " ").replace(/\n\s*\n+/g, "\n\n").trim();
  old?.remove();
  const host = document.createElement("div"), shadow = host.attachShadow({mode: "closed"}), page = document.createElement("main");
  host.id = "pacific-reader";
  host.style.cssText = "all:initial;position:fixed;inset:0;z-index:2147483647;overflow:auto;background:Canvas;color-scheme:light dark";
  const style = document.createElement("style");
  style.textContent = ":host{background:light-dark(#fff,#1d1d1f)!important}main{box-sizing:border-box;max-width:44rem;margin:0 auto;padding:56px 24px 120px;font:19px/1.62 'New York','Source Serif 4','Noto Serif',Georgia,serif;color:light-dark(#1d1d1f,#dededf);overflow-wrap:break-word}h1{font-size:34px;line-height:1.18;margin:0 0 6px}h2{font-size:25px;line-height:1.25;margin:1.6em 0 .4em}h3,h4{font-size:20px;margin:1.5em 0 .3em}.from{font:14px Inter,system-ui,sans-serif;color:light-dark(#6e6e73,#98989d);margin:0 0 30px;padding-bottom:18px;border-bottom:1px solid light-dark(#e2e2e5,#3a3a3c)}a{color:light-dark(#0066cc,#4ba0ff);text-decoration:none}a:hover{text-decoration:underline}img{max-width:100%;height:auto;border-radius:8px;display:block;margin:1.2em auto}figure{margin:1.4em 0}figcaption,small{font:14px/1.45 Inter,system-ui,sans-serif;color:light-dark(#6e6e73,#98989d)}pre,code{font:15px/1.5 ui-monospace,monospace}pre{overflow:auto;background:light-dark(#f5f5f7,#2a2a2c);padding:14px 16px;border-radius:10px}blockquote{margin:1.2em 0;padding-left:18px;border-left:3px solid light-dark(#d2d2d7,#48484a)}table{border-collapse:collapse;display:block;overflow:auto}td,th{border:1px solid light-dark(#d2d2d7,#48484a);padding:6px 10px;font-size:15px}";
  const title = document.createElement("h1"), from = document.createElement("p");
  title.textContent = name; from.className = "from"; from.textContent = location.hostname.replace(/^www\./, "");
  const first = body.querySelector("h1"); if (first && first.textContent.trim() === name) first.remove();
  page.append(title, from, ...body.childNodes); shadow.append(style, page);
  document.documentElement.append(host); document.documentElement.style.overflow = "hidden";
  host.tabIndex = -1; host.focus({preventScroll: true});
  return true;
})
