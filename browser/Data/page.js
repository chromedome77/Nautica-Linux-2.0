// Runs in the main frame of every page, apart from the page's own scripts. post() goes to the browser and nowhere else.
(() => {
  const shown = e => e && e.offsetWidth > 0 && e.offsetHeight > 0 && !e.disabled;
  const place = e => { const r = e.getBoundingClientRect(); return {x: r.left, y: r.top, w: r.width, h: r.height}; };
  const texts = ["", "text", "email", "tel", "url"];
  const fields = root => [...root.querySelectorAll("input")].filter(shown);
  // The field for the name is the last one for text before the password.
  const nameOf = secret => fields(secret.form || document).filter(i => i === secret || texts.includes(i.getAttribute("type") || "")).reduce((found, i, n, all) => i === secret ? all[n - 1] || null : found, null);
  const login = e => {
    if (!(e instanceof HTMLInputElement)) return false;
    if (e.type === "password") return e.autocomplete !== "new-password";
    return texts.includes(e.getAttribute("type") || "") && /user|e-?mail|log-?in|account/i.test([e.autocomplete, e.name, e.id, e.placeholder].join(" ")) && !/search|newsletter|subscribe/i.test((e.form?.action || "") + e.name + e.id);
  };
  let last = "";
  addEventListener("focusin", e => { if (login(e.target)) post("login", place(e.target)); }, true);
  addEventListener("focusout", e => { if (login(e.target)) post("login", null); }, true);
  addEventListener("scroll", () => { if (login(document.activeElement)) post("login", null); }, {capture: true, passive: true});
  const signed = root => {
    const secrets = fields(root).filter(i => i.type === "password" && i.value);
    const names = fields(root).filter(i => login(i) && i.type !== "password" && i.value);
    if (names.length) last = names[0].value;
    if (secrets.length) post("signed", {name: nameOf(secrets[0])?.value || last, password: secrets[secrets.length - 1].value});
    else if (last) post("named", last);
  };
  addEventListener("submit", e => signed(e.target), true);
  // Many sites have no form that is sent: a button, or Return, does it.
  addEventListener("click", e => { const b = e.target.closest?.("button, input[type=submit], [role=button]"); if (b) signed(b.form || document); }, true);
  addEventListener("keydown", e => { if (e.key === "Enter" && login(e.target)) signed(e.target.form || document); }, true);
  // What the bar's buttons need to know.
  const tell = () => {
    let long = 0;
    for (const p of document.querySelectorAll("article p, main p, [role=main] p, p")) { const n = (p.textContent || "").trim().length; if (n > 80) long += n; if (long > 1400) break; }
    const about = n => document.querySelector(`meta[property="og:${n}"], meta[name="${n}"]`)?.content || "";
    post("about", {readable: long > 1400 && location.pathname.length > 1, description: about("description").slice(0, 300)});
  };
  addEventListener("load", () => setTimeout(tell, 200));
  addEventListener("DOMContentLoaded", () => setTimeout(tell, 50));
})();
