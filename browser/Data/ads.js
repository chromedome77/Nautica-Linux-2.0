// Hides areas for advertisements that show nothing. The browser keeps ad networks away, but pages still keep room for them.
// Runs in the main frame of every page while trackers are blocked. `trackers` is the list of them, set in front of this.
(() => {
  // A whole word of a name: ad-slot, top_ads, dotcom-ad, adSlot. Not header, shadow or upload.
  const word = /(^|[-_])(ads?|advert(s|isement|isements)?|dfp|gpt)($|[-_])|^ad(slot|unit|sense|sbygoogle|container|wrapper|banner)|[a-z]Ad(Slot|Unit|Container|Wrapper|Banner)s?([-_]|$)|^ad(Slot|Unit|Container|Wrapper|Banner)/;
  const places = ["class", "id", "data-testid", "data-component"];
  const maybe = places.flatMap(p => ["ad-", "-ad", "ad_", "_ad", "ads", "adslot", "adunit", "adcontainer", "adwrapper", "adbanner", "advert", "dfp", "gpt"].map(w => `[${p}*="${w}" i]`)).concat('[class~="ad" i]', '[id="ad" i]', '[class*="Ad"]', "[data-ad-slot]", "[data-ad-unit]", "[data-ad]").join();
  const named = e => e.hasAttribute("data-ad-slot") || e.hasAttribute("data-ad-unit") || e.hasAttribute("data-ad") || places.some(p => (e.getAttribute(p) || "").split(/\s+/).some(w => word.test(w)));
  // Parts of a page that are never an area for an advertisement, whatever they are called.
  const parts = "html, body, main, article, header, nav, footer, form, [role=main], [contenteditable]";
  const label = /^(advert(isement|ising)?s?|ads?|ad feedback|sponsored|promoted|paid content|report (this )?ad|why this ad\??|remove ads|skip (ad|advertisement)|(story|article) continues below( (this )?ad(vertisement)?)?|continue reading( the main story)?|scroll to continue|[\s.…:|×-]*)[.…:]*$/i;
  const hosts = trackers.filter(t => !t.includes("/"));
  const kept = address => { try { const h = new URL(address, location.href).hostname; return hosts.some(t => h === t || h.endsWith("." + t)); } catch { return false; } };
  const big = e => { const r = e.getBoundingClientRect(); return r.width > 3 && r.height > 3; };
  // What is only transparent or not visible yet counts as there. Pages often show it a moment later.
  const seen = e => e.checkVisibility();
  // An area is a box of some size, not a word in a line of text.
  const area = e => e.offsetHeight >= 20 && e.offsetWidth >= 100 && !getComputedStyle(e).display.startsWith("inline");

  // Whether somebody would see something in it, apart from the word "Advertisement".
  const shows = root => {
    const view = root.ownerDocument.defaultView, walk = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
    for (let n = walk.currentNode, count = 0; n; n = walk.nextNode()) {
      if (++count > 1500) return true; // that much is no empty area
      if (n.nodeType === 3) {
        const t = n.data.trim();
        if (t && !/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(n.parentElement?.tagName) && !label.test(t) && n.parentElement && seen(n.parentElement)) { return true; }
        continue;
      }
      switch (n.tagName.toUpperCase()) {
      case "IFRAME": {
        if (!seen(n) || !big(n) || kept(n.src)) break;
        let inside = null;
        try { inside = n.contentDocument; } catch {}
        // Another site's page can't be looked into, so it counts.
        if (!inside || (inside.body && shows(inside.body))) return true;
        break;
      }
      case "IMG": if (seen(n) && !kept(n.currentSrc || n.src) && (n.complete ? n.naturalWidth > 3 && big(n) : true)) return true; break;
      case "VIDEO": case "AUDIO": case "CANVAS": case "OBJECT": case "EMBED": case "INPUT": case "SELECT": case "TEXTAREA": case "SVG": if (seen(n) && big(n)) return true; break;
      default:
        if (n.shadowRoot && [...n.shadowRoot.children].some(c => c.tagName !== "STYLE" && shows(c))) return true;
        if (big(n) && seen(n) && view?.getComputedStyle(n).backgroundImage.includes("url(")) return true;
      }
    }
    return false;
  };

  // No height instead of display: none. What loads only when it comes into view still does, and what is inside can still be measured.
  const flat = {height: "0", "min-height": "0", "max-height": "0", "padding-top": "0", "padding-bottom": "0", "margin-top": "0", "margin-bottom": "0", "border-top-width": "0", "border-bottom-width": "0", "flex-basis": "auto", overflow: "hidden"};
  const hidden = new Map(), first = new WeakMap();
  const hide = e => {
    if (!hidden.has(e)) hidden.set(e, Object.keys(flat).map(k => [k, e.style.getPropertyValue(k), e.style.getPropertyPriority(k)]));
    for (const k in flat) e.style.setProperty(k, flat[k], "important");
  };
  const show = e => { for (const [k, v, p] of hidden.get(e)) v ? e.style.setProperty(k, v, p) : e.style.removeProperty(k); hidden.delete(e); };

  // Some pages keep the room in a box further out, which has other things as well, such as CNN's header. It gives up its least height.
  const eased = new Map();
  const ease = (e, height) => {
    for (let p = e.parentElement, n = 0; p && n < 6 && !p.matches("html, body, main, article, [role=main]"); p = p.parentElement, n++) {
      const least = parseFloat(getComputedStyle(p).minHeight);
      if (hidden.has(p) || eased.has(p) || !(least >= height * 0.9 && least <= height + 200)) continue;
      eased.set(p, [e, p.style.getPropertyValue("min-height"), p.style.getPropertyPriority("min-height")]);
      p.style.setProperty("min-height", "0", "important");
    }
  };
  const restore = () => {
    for (const [p, [e, v, i]] of eased) if (!hidden.has(e)) { v ? p.style.setProperty("min-height", v, i) : p.style.removeProperty("min-height"); eased.delete(p); }
  };

  const PATIENCE = 1500; // for an area that has just appeared
  let timer = 0;
  const soon = (ms = 500) => { timer ||= setTimeout(() => { timer = 0; look(); }, ms); };
  const look = () => {
    for (const e of [...hidden.keys()]) if (!e.isConnected) hidden.delete(e); else if (shows(e)) show(e); else if (e.offsetHeight) hide(e);
    restore();
    const now = performance.now();
    let wait = false;
    for (const e of document.querySelectorAll(maybe)) {
      if (hidden.has(e) || !(e instanceof HTMLElement) || !named(e) || !area(e) || e.matches(parts) || e.querySelector("main, article, [role=main]") || shows(e)) continue;
      if (!first.has(e)) first.set(e, now);
      if (now - first.get(e) < PATIENCE) { wait = true; continue; }
      const height = e.offsetHeight;
      hide(e);
      // What is around it and has nothing else goes with it.
      for (let p = e.parentElement, n = 0; p && n < 5 && !p.matches(parts) && !hidden.has(p) && !p.querySelector("main, article, [role=main]") && !shows(p); p = p.parentElement, n++) if (p.offsetHeight) hide(p);
      ease(e, height);
    }
    if (wait) soon(PATIENCE);
  };
  let started = false;
  const start = () => {
    if (started || !document.body) return;
    started = true;
    look();
    new MutationObserver(() => soon()).observe(document.documentElement, {childList: true, subtree: true, attributes: true, attributeFilter: ["src", "class", "hidden"]});
    // Pictures and frames that arrive change nothing in the document.
    document.addEventListener("load", e => { if (/^(IMG|IFRAME)$/.test(e.target.tagName)) for (const h of hidden.keys()) if (h.contains(e.target)) return soon(50); }, true);
  };
  // Some pages never finish loading, so the document is enough after a moment.
  addEventListener("load", () => setTimeout(start, 200));
  addEventListener("DOMContentLoaded", () => setTimeout(start, 1200));
})();
