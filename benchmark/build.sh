#!/bin/sh
# Builds PacificBench: the engine (build/bench) and the app around it (build/PacificBench.app).
#   build.sh            both.   build.sh engine   only the engine
# x86-64-v3 is every processor with AVX2, since about 2013. Needs gcc 15, glslc (package shaderc) and the OpenCL headers.
set -e
cd "$(dirname "$0")"; mkdir -p build
for d in /usr/include /opt/cuda/include; do [ -e "$d/CL/cl.h" ] && CL="-isystem $d" && break; done
[ -n "$CL" ] || { echo "The OpenCL headers are missing: package opencl-headers." >&2; exit 1; }
[ "$CL" = "-isystem /usr/include" ] && CL=
FLAGS="-std=gnu++20 -O3 -march=x86-64-v3 -ffp-contract=fast -Wall -Wextra -Wno-misleading-indentation -Wno-psabi -Wno-missing-field-initializers -Wno-unused-result"
for f in engine/shaders/*.comp engine/shaders/*.vert engine/shaders/*.frag; do glslc --target-env=vulkan1.3 -O "$f" -o "build/$(basename "$f").spv"; done
jobs=; for f in engine/*.cpp; do g++ $FLAGS $CL -c "$f" -o "build/$(basename "$f" .cpp).o" & jobs="$jobs $!"; done
for j in $jobs; do wait "$j"; done
g++ build/cpu.o build/photo.o build/video.o build/model.o build/desktop.o build/memory.o build/opencl.o build/vulkan.o build/main.o -o build/bench -lOpenCL -lz -ldl -pthread
[ "$1" = engine ] && exit
rm -rf build/PacificBench.app
../sdk/PacificApp/bundle PacificBench --out build
mkdir build/PacificBench.app/Contents/Helpers
cp build/bench build/PacificBench.app/Contents/Helpers/bench
