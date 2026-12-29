// Called with a name and a password. Puts them where somebody would have typed them.
((name, password) => {
  const shown = e => e && e.offsetWidth > 0 && e.offsetHeight > 0 && !e.disabled && !e.readOnly;
  const put = (e, text) => {
    if (!e) return;
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(e, text);
    for (const kind of ["input", "change"]) e.dispatchEvent(new Event(kind, {bubbles: true}));
  };
  const at = document.activeElement, root = at?.form || document, all = [...root.querySelectorAll("input")].filter(shown);
  const secret = at?.type === "password" ? at : all.find(i => i.type === "password");
  const names = all.filter(i => ["", "text", "email", "tel"].includes(i.getAttribute("type") || ""));
  put(at && at !== secret && names.includes(at) ? at : secret ? names.filter(i => secret.compareDocumentPosition(i) & 2).pop() : names[0], name);
  put(secret, password);
  return !!secret;
})
