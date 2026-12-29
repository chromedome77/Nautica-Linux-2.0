#!/bin/bash
set -eu
cd "$(dirname "$0")"
stage=$(realpath "${1:?Pass the same staging directory as dependencies.sh}")
app="$stage/Tidepool.app/Contents"
mkdir -p "$app"/{Linux,MacOS,Resources}
cp Info.plist "$app/"
cp Assets/* "$app/Resources/"
cp "$stage/physx/LICENSE.md" "$app/Resources/PhysX-LICENSE.md"
cp "$stage/glm-1.0.1/copying.txt" "$app/Resources/GLM-LICENSE.txt"
cat > "$app/MacOS/Tidepool" <<'LAUNCH'
#!/bin/sh
here=$(cd -P -- "${0%/*}/../Linux" && pwd) && exec "$here/Tidepool" "$@"
LAUNCH
chmod 755 "$app/MacOS/Tidepool"

flags=(-std=c++17 -O3 -DNDEBUG -DPX_PHYSX_STATIC_LIB -I"$stage/physx/include" -I"$stage/glm-1.0.1")
g++ "${flags[@]}" -c World/Flight.cpp -o "$stage/flight.o"
g++ "${flags[@]}" $(pkg-config --cflags epoxy cairo libjpeg) -c World/Coast.cpp -o "$stage/coast.o"
link=(-parse-as-library -O -import-objc-header World/World.h "$stage/flight.o" "$stage/coast.o"
      -L "$stage/lib/bin/linux.x86_64/release" -Xlinker --start-group -lPhysXExtensions_static -lPhysX_static
      -lPhysXCooking_static -lPhysXPvdSDK_static -lPhysXCommon_static -lPhysXFoundation_static -Xlinker --end-group
      -lstdc++ -lepoxy -ljpeg -lcairo)
# Keep the flags out of the Pacific SDK wrapper's grep for Web imports.
printf '"%s"\n' "${link[@]}" -o "$app/Linux/Tidepool" > "$stage/app.rsp"
swiftc *.swift "@$stage/app.rsp"
kit=/usr/lib/pacific-native/Kit
swiftc Recipe.swift Prompt.swift Tests/Lab.swift "${link[@]}" -I "$kit" -L "$kit" -lPacificNativeKit -o "$stage/check"
"$stage/check"
