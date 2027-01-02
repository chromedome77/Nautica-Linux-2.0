"""Check a clean source export before publishing it."""
from pathlib import Path
from urllib.parse import unquote, urlsplit
import ast, plistlib, re

root = Path(__file__).resolve().parents[1]
links = re.compile(r'\]\(([^)]+)\)|<img [^>]*src="([^"]+)"')
index = (root/'README.md').read_text()
apps = [unquote(p) for p in re.findall(r'^\| \[.+?\]\(([^)]+)\)', index, re.M)]
assert len(apps) == len(set(apps)) and f'{len(apps)} standalone' in index
catalog = (root/'Apps/README.md').read_text()
entries = [unquote(path) for path in re.findall(r'\[[^\[\]]+\]\(\.\./([^)]+/)\)', catalog)]
assert '## Apps\n' in index and '](Apps/)' in index
assert sorted(entries) == sorted(apps), set(entries) ^ set(apps)
for app in apps:
    assert (root/app).is_dir(), app
    assert any(f.suffix in {'.swift','.py'} for f in (root/app).rglob('*')), app
bundles, checked = {}, 0
for f in root.rglob('*'):
    if '.git' in f.parts: continue
    assert not f.is_symlink(), f
    if not f.is_file(): continue
    assert f.suffix.lower() not in {'.key','.pem','.sqlite','.db','.p12','.pfx','.o','.so','.log','.pyc'}, f
    assert f.name not in {'Inventory.json','.env','.netrc','credentials.json','auth.json'}, f
    data = f.read_bytes()
    assert not data.startswith((b'\x7fELF',b'MZ\x90\x00',b'PK\x03\x04')), f
    if f.suffix == '.py': ast.parse(data, str(f))
    if f.name == 'Info.plist':
        info = plistlib.loads(data)
        if f == root/'native/extensions/Temperature.pax/Info.plist':
            assert info['Identifier']=='org.pacific.temperature' and (f.parent/info['EntryPoint']).is_file()
            continue
        ident = info['CFBundleIdentifier']
        assert ident not in bundles and 'PKConvertedFrom' not in info, f
        assert info['CFBundleDeveloperName'] and info['CFBundleShortVersionString'], f
        if f == root/'native/Info.plist':
            recipe=(root/'native/PKGBUILD').read_text().splitlines()
            assert ident=='org.pacific.desktop' and 'pkgrel='+info['CFBundleVersion'] in recipe and 'pkgver='+info['CFBundleShortVersionString'] in recipe
        else:
            assert int(info['CFBundleVersion']) >= 1 and any(f.is_relative_to(root/app) for app in apps), f
        bundles[ident] = f
    if f.suffix == '.md':
        for path, image in links.findall(data.decode()):
            link = urlsplit(path or image)
            if link.scheme or not link.path: continue
            target = (f.parent/unquote(link.path)).resolve()
            assert target.is_relative_to(root) and target.exists(), (f, target)
            checked += 1
    if b'\0' not in data:
        assert not re.search(rb'-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----|gh[pousr]_[a-zA-Z0-9]{30,}|github_pat_\w{36,}|sk-(?:proj-)?[\w-]{35,}',data), f
print(f'{len(apps)} apps, {len(bundles)} property lists, {checked} local links checked')
