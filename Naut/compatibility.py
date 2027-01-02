"""Offer individual links without replacing legacy commands or whole directories."""
import os
import pwd
import sys
import tempfile
from pathlib import Path

def migrate(home, executable, dry_run):
    native = home / '.local/bin'
    legacy = Path(pwd.getpwuid(os.getuid()).pw_dir) / '.local/bin'
    plan = {native / 'naut': executable}
    if legacy != native and legacy.parent.parent.is_dir():
        plan[legacy / 'naut'] = executable
        for command in sorted(native.glob('*')):
            if command.name != 'naut' and command.is_file() and os.access(command, os.X_OK):
                plan[legacy / command.name] = command
    profile = home / '.nix-profile/bin/naut'
    if profile.is_symlink() and profile.readlink() == native / 'naut':
        plan[profile] = executable
    todo = []
    for link, target in plan.items():
        if link.parent.resolve() != link.parent:
            print('Skip redirected directory',link.parent)
            continue
        if link.is_symlink() and link.readlink() == target:
            continue
        old = link.readlink() if link.is_symlink() else None
        if old is not None or link.exists():
            if link.name != 'naut' or old not in (home/'Projects/Naut/naut',native/'naut'):
                print('Keep existing',link)
                continue
        print('Link',link,'->',target)
        todo.append((link,target,old))
    if dry_run or not todo:
        return
    if not sys.stdin.isatty() or input('Type LINK to approve: ') != 'LINK':
        sys.exit('Cancelled')
    for link,target,old in todo:
        link.parent.mkdir(parents=True,exist_ok=True)
        if old is None:
            link.symlink_to(target)
        else:
            with tempfile.TemporaryDirectory(dir=link.parent) as tmp:
                new = Path(tmp)/'naut'
                new.symlink_to(target)
                if not link.is_symlink() or link.readlink()!=old:
                    sys.exit('Link changed during review')
                new.replace(link)
