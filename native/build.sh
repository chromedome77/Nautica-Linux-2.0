#!/bin/bash
set -eo pipefail
ulimit -c 0
cd "$(dirname "$0")"
out=$(realpath -m "$1")
mkdir -p "$out/icons"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
compiler=swiftc
if [[ -n $SWIFTC ]]; then
    compiler=$SWIFTC
elif [[ -x $HOME/.local/share/pacific-swift/toolchain/usr/bin/swiftc ]]; then
    compiler=$HOME/.local/share/pacific-swift/toolchain/usr/bin/swiftc
    export LD_LIBRARY_PATH="$HOME/.local/share/pacific-swift/compat"
fi
mkdir -p "$out/Kit"
mapfile -t kit < <(find Kit -name '*.swift' | sort)
mapfile -t sources < <(find Swift -name '*.swift' | sort)
frames() {
    "$compiler" -static-stdlib -I "${1:-$out/Kit}" FrameThemes.swift "$work/Kit.o" -o "$work/frames" &&
    "$work/frames" | python3 -IB generators/window_lights.py "$out/themes"
}
if [[ ${2:-} == --frames ]]; then
    "$compiler" -Onone -whole-module-optimization -parse-as-library -static-stdlib \
        -emit-module -module-name PacificNativeKit -emit-module-path "$work/PacificNativeKit.swiftmodule" \
        -emit-object Kit/Geometry/Layout.swift Kit/Style/{Style,DiminutiveTitleBar,TitleBarTheme}.swift Kit/Controls/Menu.swift Kit/Apps/Camera.swift -o "$work/Kit.o"
    frames "$work"
    exit
fi
# Steps that don't need each other run at the same time. finish waits for them and stops the build if one failed.
jobs=()
together() { "$@" & jobs+=($!); }
finish() { local job bad=0; for job in "${jobs[@]}"; do wait "$job" || bad=1; done; jobs=(); return $bad; }
xml=$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml
wayland-scanner client-header "$xml" "$work/xdg-shell.h"
wayland-scanner private-code "$xml" "$work/xdg-shell.c"
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
objects=()
for protocol in stable/presentation-time/presentation-time unstable/xdg-foreign/xdg-foreign-unstable-v{1,2} staging/xdg-dialog/xdg-dialog-v1; do
    name=${protocol##*/}
    wayland-scanner client-header "$protocols/$protocol.xml" "$work/$name.h"
    wayland-scanner private-code "$protocols/$protocol.xml" "$work/$name.c"
    cc -fPIC -O2 -c "$work/$name.c" -o "$work/$name.o"
    objects+=("$work/$name.o")
done
deps="wayland-client wayland-cursor wayland-egl egl glesv2 freetype2 libpng libturbojpeg lcms2 xkbcommon libseccomp vterm harfbuzz glib-2.0"
c++ -std=c++17 -O3 -Wall -Wextra -fno-exceptions -fPIC -fstack-protector-strong -c Swift/Bridge/FileNames.cpp -o "$work/names.o"
"$compiler" -O -whole-module-optimization -static-stdlib -import-objc-header Swift/Bridge/FileNames.h \
    Swift/Files/FileNameIndex.swift tests/FileNames.swift "$work/names.o" -o "$work/names-test"
"$work/names-test"
cc -Wall -Wextra -Wno-unused-parameter -fstack-protector-strong -fPIC -O3 -I"$work" $(pkg-config --cflags $deps) -c Swift/Bridge/Bridge.c -o "$work/bridge.o"
for name in PlayerVideo PlayerChannel; do
    cc -Wall -Wextra -Werror -fstack-protector-strong -fPIC -O3 $(pkg-config --cflags egl glesv2) -c Swift/Bridge/"$name.c" -o "$work/$name.o"
    objects+=("$work/$name.o")
done
c++ -std=c++17 -O3 -fPIE -pie -fstack-protector-strong -Wl,-z,relro,-z,now -Wall -Wextra -Werror PlayerVideo.cpp $(pkg-config --cflags --libs libavformat libavcodec libavutil libva libva-drm libdrm) -o "$out/pacific-video"
cc -Wall -Wextra -Wno-unused-parameter -fPIC -O2 $(pkg-config --cflags vterm) -c Swift/Bridge/Terminal.c -o "$work/terminal.o"
cc -Wall -Wextra -Wno-unused-parameter -O2 tests/Terminal.c $(pkg-config --cflags --libs vterm) -o "$work/terminal-test"
"$work/terminal-test"
c++ -std=c++17 -O3 -fPIE -pie -fstack-protector-strong -Wall -Wextra -Werror -Wl,-z,relro,-z,now PlayerMP3.cpp -lmpg123 -lsoxr -o "$out/pacific-mp3"
c++ -std=c++17 -O3 -fPIC -shared -fstack-protector-strong -Wall -Wextra -Werror -Wl,-z,relro,-z,now PlayerPCM.cpp -o "$out/libpacific-pcm.so"
python3 -IB tests/pcm.py "$out/libpacific-pcm.so"
cc -Wall -fPIC -O2 -shared GnomeDisplay.c $(pkg-config --cflags --libs libpipewire-0.3) -o "$out/GnomeDisplay.so"
cc -fPIC -O2 -c "$work/xdg-shell.c" -o "$work/xdg.o"
"$compiler" -O -whole-module-optimization -parse-as-library -static-stdlib \
    -emit-module -module-name PacificNativeKit -emit-module-path "$out/Kit/PacificNativeKit.swiftmodule" \
    -emit-object "${kit[@]}" -o "$work/Kit.o"
ar rcs "$out/Kit/libPacificNativeKit.a" "$work/Kit.o"
geometry() {
    "$compiler" -O -static-stdlib -I "$out/Kit" tests/Geometry.swift "$out/Kit/libPacificNativeKit.a" -o "$work/geometry" &&
    "$work/geometry" tests/hybrid.tsv
}
behavior() {
    "$compiler" -O -static-stdlib -I "$out/Kit" tests/Behavior.swift "$out/Kit/libPacificNativeKit.a" -o "$work/behavior" &&
    mkdir "$work/storage" && "$work/behavior" "$work/storage"
}
improvement() {
    "$compiler" -O -static-stdlib -I "$out/Kit" Swift/Apps/Terminal/HydraImprovement.swift Swift/Apps/Terminal/HydraActivity.swift tests/HydraImprovementTests.swift "$out/Kit/libPacificNativeKit.a" -o "$work/improvement" &&
    "$work/improvement"
}
desktop() {
    "$compiler" -O -whole-module-optimization -static-stdlib -I "$out/Kit" "$work/Kit.o" -import-objc-header Swift/Bridge/Bridge.h \
        "${sources[@]}" "$work/terminal.o" "$work/bridge.o" "$work/names.o" "$work/xdg.o" "${objects[@]}" $(pkg-config --libs $deps) \
        -Xlinker -z -Xlinker relro -Xlinker -z -Xlinker now -o "$out/PacificNative"
}
pictures() {
    local icon
    for icon in icons/*.svg; do
        rsvg-convert -w 96 -h 96 "$icon" > "$out/icons/$(basename "$icon" .svg).png" || return 1
    done
    python3 -I generators/art.py "$out/icons"
}
# Optional: Preview's colours on an NVIDIA card. Without it they are calculated on the processor.
photo() {
    local nvcc=${NVCC:-/opt/cuda/bin/nvcc}
    rm -f "$out/libpacific-photo.so"
    [[ -x $nvcc ]] || return 0
    "$nvcc" -std=c++17 -O3 --fmad=false --shared --cudart=static -Xcompiler=-fPIC,-fvisibility=hidden,-fstack-protector-strong \
        -Xlinker=-z,relro,-z,now,-z,noexecstack --generate-code=arch=compute_120,code=sm_120 --generate-code=arch=compute_75,code=compute_75 \
        photo_gpu.cu -o "$out/libpacific-photo.so"
}
search() {
    "$compiler" -static-stdlib Swift/Settings/{SettingsNavigation,SettingsModules,SettingsSearch}.swift tests/Search.swift -o "$work/search" &&
        python3 -IB -c 'import plistlib; print("\n-\n".join("\n".join("\t".join(p.values()) for p in g) for g in plistlib.load(open("panes.plist","rb"))))' | "$work/search"
}
together search
together cc -O2 -Wall -Wextra -Wno-unused-parameter -Werror -o "$out/pacific-native-accessibility" Accessibility.c $(pkg-config --cflags --libs atk-bridge-2.0 atk json-glib-1.0)
together desktop
together "$compiler" -O -static-stdlib -I "$out/Kit" PreferencesCLI.swift "$out/Kit/libPacificNativeKit.a" -o "$out/pacific-preferences"
together geometry
together behavior
together improvement
together "$compiler" -O -static-stdlib -I "$out/Kit" Verify.swift "$out/Kit/libPacificNativeKit.a" -o "$out/pacific-native-check"
together "$compiler" -O -static-stdlib Pilot.swift -o "$out/pacific-native-pilot"
together pictures
together frames
together photo
rm -rf "$out/pointers"
together python3 -I generators/pointers.py "$out/pointers"
together python3 -I generators/sounds.py "$out/sounds"
finish
cp artwork/letters/*.png "$out/pointers/"*.png "$out/icons/"
cp artwork/letters/*.svg "$out/sources/"
cp PreferenceDefaults.plist icons/LaunchServices.plist "$out/icons/"
cp characters.tsv rooms.tsv "$out/icons/"
