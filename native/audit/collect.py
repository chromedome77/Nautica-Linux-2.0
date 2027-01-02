"""Run from the pacific-native tree with pacman-contrib, binutils and ripgrep."""
import pathlib
import re
import subprocess
from functools import lru_cache

def run(*args):
    return subprocess.run(args, text=True, capture_output=True, check=True).stdout.strip()

@lru_cache(None)
def linked(path):
    with path.open('rb') as file:
        if file.read(4) != b'\x7fELF':
            return ()
    return re.findall(r'NEEDED.*?\[(.*?)\]', run('readelf', '-dW', path))

def relative(path):
    return str(path).replace(str(pathlib.Path.home()), '~')

packages = run('pacman', '-Q').splitlines()
print('Installed GTK, GDK, Libadwaita, WebKit, VTE and Pacific packages')
print(*[p for p in packages if re.search('gtk|gdk|libadwaita|webkit|^vte|^pacific', p)], sep='\n')
for name in ['gtk3', 'gtk4', 'libadwaita', 'gdk-pixbuf2']:
    print('\nDirect and transitive installed reverse dependencies of', name)
    if any(p.startswith(name+" ") for p in packages):
        print(*sorted(set(run('pactree', '-url', name).splitlines())), sep=' ')
    else:
        print('Absent')
for pkg in run('pacman', '-Qq').splitlines():
    if pkg.startswith('pacific'):
        print('\nDirect package requirements for', pkg)
        print(run('pactree', '-uld1', pkg).replace('\n', ' '))
        print('Related direct and transitive packages')
        print(*sorted(p for p in run('pactree', '-ul', pkg).splitlines() if re.search('gtk|gdk|libadwaita|webkit|^vte', p)))
print('\nELF DT_NEEDED matches in Pacific installations and local applications')
roots = [*pathlib.Path('/usr/lib').glob('pacific*'), pathlib.Path.home() / 'Applications', pathlib.Path.home() / '.local/opt']
for root in sorted(roots):
    for path in sorted(root.rglob('*')):
        if not path.is_file() or path.is_symlink():
            continue
        deps = [p for p in linked(path) if re.search('gtk|gdk|adwaita|webkit|vte|libpacific',p,re.I)]
        if deps:
            print(relative(path), *deps)
print('\nGTK/GDK references in Pacific source, including comments, adapters and tests')
print(run('rg','-il',r'gtk|gdk|adwaita|webkit2','-g','*.{py,c,h,swift,sh,conf,css,xml}','-g','PKGBUILD','-g','!native/artwork/**','-g','!Packages/**','.'))
