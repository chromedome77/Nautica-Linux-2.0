// A page that is dark already stays as it is.
(() => {
  const light = e => { const m = getComputedStyle(e).backgroundColor.match(/[\d.]+/g)?.map(Number); return !m || m[3] === 0 ? null : (m[0] * 299 + m[1] * 587 + m[2] * 114) / 1000; };
  const v = light(document.body) ?? light(document.documentElement) ?? 255;
  if (v > 110) document.documentElement.dataset.ternDark = '';
})();
