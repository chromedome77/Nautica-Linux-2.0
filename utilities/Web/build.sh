#!/usr/bin/bash
# Private PacificWeb variant. The frame support and navigation policy come from Nautica’s Tern browser.
set -euo pipefail
cmp ../web/engine/pacificweb.h /usr/lib/pacific-swift/include/web/pacificweb.h
mkdir -p .build/{web,sdk/C,wrapper}
cp -r ../web/engine .build/web/
cp ../sdk/C/userfiles.h .build/sdk/C/
patch -s --batch --fuzz=0 -p1 -d .build/web/engine <Web/client.patch
cd .build
flags=(-std=c++20 -O2 -fPIC -fvisibility=hidden -fvisibility-inlines-hidden -fno-rtti -fstack-protector-strong -DUSING_CEF_SHARED -DNDEBUG -DCEF_API_VERSION=15800 -I/usr/include/cef -Wno-deprecated-declarations)
find /usr/src/cef/libcef_dll -name '*.cc' -print0 | xargs -0 -n1 -P5 bash -ec '
    obj="wrapper/${1//\//_}.o"
    if [[ ! -f "$obj" || "$obj" -ot "$1" ]]; then
        g++ -std=c++20 -O1 -fPIC -fvisibility=hidden -fvisibility-inlines-hidden -fno-rtti -fstack-protector-strong \
            -DUSING_CEF_SHARED -DNDEBUG -DCEF_API_VERSION=15800 -I/usr/include/cef -I/usr/src/cef -w -DWRAPPING_CEF_SHARED -c "$1" -o "$obj"
    fi
' wrapper
ar rcs wrapper.a wrapper/*.o
g++ "${flags[@]}" $(pkg-config --cflags gtk+-3.0 gdk-wayland-3.0) -shared -Wl,-z,relro,-z,now,-z,defs,-soname,libpacificweb.so \
  web/engine/{draw,view,page,engine}.cc wrapper.a -L/usr/lib/cef -lcef -Wl,-rpath,/usr/lib/cef \
  $(pkg-config --libs gtk+-3.0 gdk-wayland-3.0 wayland-client wayland-egl egl glesv2) -o libpacificweb.so.new
mv libpacificweb.so.new libpacificweb.so
