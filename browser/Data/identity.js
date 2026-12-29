// Scripts ask the page's own objects who this is, so those give the same answer as the request did.
(() => {
  const mark = Symbol.for("pacific.identity"), as = window[mark];
  if (!as) return;
  delete window[mark];
  const own = Navigator.prototype;
  const answers = {...as, appVersion: as.userAgent.replace(/^Mozilla\//, "")};
  for (const [name, value] of Object.entries(answers)) {
    const get = {[name]() { return value; }}[name];
    try { Object.defineProperty(own, name, {get, set: undefined, enumerable: true, configurable: true}); } catch {}
  }
  if (!as.vendor.startsWith("Apple")) return;
  // Safari has none of these.
  for (const name of ["userAgentData", "deviceMemory", "connection", "getBattery"])
    try { delete own[name]; } catch {}
  // Chromium gives this to the page a moment later. Until then it finds no place for it, and the engine takes the place away before the page begins.
  try { Object.defineProperty(window, "chrome", {get() {}, set() {}, configurable: true}); } catch {}
})();
