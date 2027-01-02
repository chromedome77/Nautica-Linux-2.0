#!/usr/bin/python3 -I
"""Overlay Terminal on a disposable Native 226.1 source or unsealed system stage."""
from pathlib import Path
import argparse
import shutil
import sys

source=Path(__file__).resolve().parent

def integrate(root,system):
    apps=root/'host/apps'
    service=apps/'app_service.napp'
    body=service.read_text()
    anchor='        changed = self.reap()\n        if packet==b"timeout":\n'
    hook='''            from host.apps import terminal_firefox
            response = terminal_firefox.poll(self, stopped)
            if response is not None:
                return response
'''
    if body.count(anchor)!=1:
        sys.exit('Unsupported applications service')
    # The desktop may be idle before the first Applications panel refresh.
    body=body.replace('else 5 if self.seen else None       # 5: new launchers','else 1       # Terminal requests and new launchers')
    if hook not in body:
        body=body.replace(anchor,anchor+hook)
    terminal=apps/'terminal_service.napp'
    if system:
        # Preserve the root trial's own home, toolchain and Finder mappings.
        current=terminal.read_text()
        new=(source/'host/apps/terminal_service.napp').read_text()
        start='    name=Path(os.environ["SHELL"]).name'
        end='    os.execve(os.environ["SHELL"]'
        marker='dir=os.environ.get("XDG_RUNTIME_DIR")) as place:'
        if start not in current or end not in current:
            sys.exit('Unsupported Terminal host')
        current=current[:current.index(start)]+new[new.index(start):new.index(end)]+current[current.index(end):]
        if 'from host.apps import terminal_firefox' not in current:
            if marker not in current:sys.exit('Missing Terminal channel')
            current=current.replace('from host.apps.terminal_nodes import Nodes','from host.apps.terminal_nodes import Nodes\nfrom host.apps import terminal_firefox')
            current=current.replace(marker,marker[:-1]+', terminal_firefox.channel(place):')
        if 'terminal_firefox.channel(place)' not in current:sys.exit('Missing Firefox channel')
        compile(current,str(terminal),'exec')
        terminal.write_text(current)
        shutil.copyfile(source/'host/apps/terminal_firefox.napp',apps/'terminal_firefox.napp')
    else:
        if 'pkgrel=226.1\n' not in (root/'PKGBUILD').read_text():
            sys.exit('Expected Native 226.1')
        for name in ('Swift','Kit','host','tests','icons'):
            shutil.copytree(source/name,root/name,dirs_exist_ok=True)
        shutil.copyfile(source/'terminal.desktop',root/'terminal.desktop')
    compile(body,str(service),'exec')
    service.write_text(body)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target',type=Path)
    parser.add_argument('--system',action='store_true',help='unsealed system payload directory')
    a=parser.parse_args()
    root=a.target.resolve()
    if root==source or root.is_relative_to('/nautica/System') or root.is_relative_to('/usr'):
        sys.exit('Use a separate staging tree')
    if a.system:
        integrate(root/'Library/CoreServices/Native',True)
        dest=root/'Applications/Utilities'
        dest.mkdir(parents=True,exist_ok=True)
        shutil.copy2(source/'firefox',dest/'firefox')
    else:
        integrate(root,False)
