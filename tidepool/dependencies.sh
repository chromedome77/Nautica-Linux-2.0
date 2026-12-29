#!/bin/bash
set -eu
cd "${1:?Pass a staging directory}"
fetch(){
    test -e "$1.tgz" || curl -fLsS "$2" -o "$1.tgz"
    echo "$3  $1.tgz" | sha256sum -c -
}
fetch physx https://codeload.github.com/NVIDIA-Omniverse/PhysX/tar.gz/4f5f47733d72bc0966af6b1e469eb76acbae7d69 44f5d3349db4107335cf8acf3178fe6d398393e70e6ea3bd059765ab4e353510
fetch glm https://codeload.github.com/g-truc/glm/tar.gz/refs/tags/1.0.1 9f3174561fd26904b23f0db5e560971cbf9b3cbda0b280f04d5c379d03bf234c
test -d glm-1.0.1 || tar xf glm.tgz
test -d physx || tar xf physx.tgz --strip-components=1 PhysX-4f5f47733d72bc0966af6b1e469eb76acbae7d69/physx
cmake -S physx/compiler/public -B pxbuild -G Ninja -DCMAKE_BUILD_TYPE=release -DTARGET_BUILD_PLATFORM=linux \
    -DPHYSX_ROOT_DIR="$PWD/physx" -DPX_GENERATE_STATIC_LIBRARIES=ON -DPX_OUTPUT_LIB_DIR="$PWD/lib" -DPX_OUTPUT_BIN_DIR="$PWD/bin" \
    -DPHYSX_CXX_FLAGS_RELEASE="-O3 -Wno-error"
ninja -C pxbuild -j "${JOBS:-8}" PhysX PhysXExtensions PhysXCooking
