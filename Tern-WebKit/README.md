# Tern WebKit 1.0.0 · build 1 (trial)

User 0101 + Codex / Claude. Tern's Swift window and Rust core on WebKitGTK instead of Chromium. `webkit.cc` implements `pacificweb.h`, so the app only gets another `libpacificweb.so`. Own app ID and data; Tern itself is untouched.

- Build: `bash build.sh`, then `python3 -B stage.py`. `.engine/root` holds Arch's signed webkit2gtk-4.1 2.54.6-1 (SHA-256 b21bca9a…b42c), used until the package is installed. GTK 3 because Pacific's Swift windows are GTK 3.
- Tests, in a private visible desktop: `Tests/urls.py`, `Tests/use.py webkit|chromium`.
- 2026-12-28, one run each with 4 pages: WebKit 1949 MB in 48 processes, Chromium Tern 1627 MB in 21. WebKit's count includes its sandbox helpers and pages kept for going back.
- `STRICT= bash build.sh` builds without Tern's rules, for other apps. Still missing there: host blocking, download progress, correcting spelling, the page's edge colour.
- Under Nautica the app sandbox forbids nested user namespaces, so this shows Reader like Tern does. See Pending Work #73.
