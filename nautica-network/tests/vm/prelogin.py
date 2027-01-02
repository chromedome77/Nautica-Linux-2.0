"""Only stage public system programs and data. No login state or user configuration."""
from pathlib import Path
import shutil

def stage(root, files, write):
    files += ['usr/bin/curl','usr/bin/nft','usr/bin/labwc','usr/bin/Xwayland','usr/bin/systemd-notify','usr/bin/env',
              'usr/lib/pacifickit-login/PacificLogin','usr/lib/libEGL_mesa.so.0',
              'usr/lib/dri/swrast_dri.so','usr/lib/libssl.so.4']
    for item in ('usr/share/fonts/inter/Inter.ttc','usr/share/X11/locale/compose.dir',
                 'usr/share/X11/locale/locale.alias','usr/share/X11/locale/en_US.UTF-8/Compose','usr/share/glvnd/egl_vendor.d/50_mesa.json',
                 'usr/lib/pacifickit-login/labwc/menu.xml','usr/lib/pacifickit-login/labwc/rc.xml'):
        (root/item).parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(Path('/')/item,root/item)
    shutil.copy('/usr/lib/pacifickit-login/check', root/'usr/lib/pacifickit-login/check')
    shutil.copytree('/usr/share/X11/xkb',root/'usr/share/xkeyboard-config-2')
    (root/'usr/share/X11/xkb').symlink_to('../xkeyboard-config-2')
    write('etc/fonts/fonts.conf','<fontconfig><dir>/usr/share/fonts</dir><cachedir>/run/greeter/fonts</cachedir></fontconfig>\n')
    write('etc/systemd/system/nautica-prelogin.target','''[Unit]
DefaultDependencies=no
Wants=nautica-boot.service pacific-login-test.service
''')
    for name,action,ordering,kind in [
        ('nautica-boot','trial','OnFailure=nautica-rescue.service','notify'),
        ('nautica-rescue','rescue','After=nautica-boot.service','oneshot'),
        ('pacific-login-test','screen','After=nautica-boot.service','oneshot')]:
        write('etc/systemd/system/'+name+'.service',f'''[Unit]
DefaultDependencies=no
{ordering}

[Service]
Type={kind}
ExecStart=/prelogin {action}
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
TimeoutStartSec={'1s' if action=='trial' else '18s'}
''')
