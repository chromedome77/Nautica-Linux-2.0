#!/bin/bash
set -eu
cd "$(dirname "$0")"
stage=$(realpath "${1:?Use the staging directory from build.sh}")
g++ -O3 -std=c++17 -I"$stage/glm-1.0.1" Tests/Frames.cpp "$stage"/{coast,flight}.o -o "$stage/frames" \
    -Wl,--start-group "$stage"/lib/bin/linux.x86_64/release/*.a -Wl,--end-group -lepoxy -lcairo -ljpeg
"$stage/frames" Assets
