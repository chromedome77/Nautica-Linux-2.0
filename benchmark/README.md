# PacificBench

Measures how fast a computer calculates, creates, draws, stores and responds. Every task is our own, and every answer is checked.

- `engine/` is the measuring program, in C++, OpenCL and Vulkan. It works without the app.
- `PacificBench/` is the app around it, in Swift: scores, a load test, four scenes, published results of other computers, and a report as an HTML file.
- `build.sh` builds both into `build/`. `build.sh engine` builds only the engine. It needs gcc 15, `glslc` (package shaderc), the OpenCL headers and `pacific-swift`.

```
build/bench                      everything, as a table
build/bench all [SECONDS]        everything, one line of JSON for each result
build/bench GROUP [SECONDS]      one part: cpu photo video model desktop memory storage opencl vulkan
build/bench check                every task against a known or a simpler answer
build/bench sustain [SECONDS]    processor and graphics card at full load together
build/bench scenes FOLDER        four pictures that the tasks can draw
build/bench info                 about this computer
```

## PacificApp window

PacificBench 0.2.0 build 2 uses [PacificApp](../sdk/PacificApp/README.md) for the window, menu, shortcuts and accessible commands. Command-1 through Command-5 change sections. Command-R starts a run and Command-Period stops it. Command-Shift-C copies the results and Command-Shift-S writes an HTML report to Documents.

[![PacificBench with five minutes selected and the Actions menu showing the available commands](../docs/showcase/bench-actions.png)](../docs/showcase/bench-actions.png)

Build from the Desktop root with the Swift SDK dependencies in the full desktop sources installed. The app embeds the selected SDK and includes its own engine.

```sh
export PACIFIC_SDK_BUILD="$(mktemp -d)/sdk"
python3 -IB sdk/build.py
sh benchmark/build.sh
benchmark/build/bench check
python3 -IB tests/benchmark_window.py benchmark/build
```

The [window test](../tests/benchmark_window.py) uses disposable homes at 1× and 2×. It stops a run during preparation, terminates a test worker after a partial score and verifies retry, clipboard, HTML output and relaunch. It then kills the real bundled engine while running and checks the previous score and saved file again. The fixture scores are synthetic. Use the engine for actual performance measurements.

## Points

1,000 points are what one fast core of a Core Ultra 7 265KF does. For gaming, memory and storage there is no single core to compare with, so there 10,000 points are the whole reference computer. The values are in `engine/reference.h` and stay as they are: only then can results of different days and computers be compared. A task whose work changes needs a new value, measured with `build/bench reference`.

A score is the geometric mean of its tasks. Vulkan has only four of OpenCL's eight tasks, so these two scores can't be compared. The points are not those of Geekbench.

## Rules for a new task

- `run()` does the same work every time and returns a sum of its answer. 0 is a mistake.
- Work stays in the cache where a real program would do that too. Otherwise the task only measures the memory.
- It gets a check against a known or a simpler answer, and on the graphics card one against the processor.
- With all cores it should reach 90 % or more of what the cores reach alone. If not, find out why.
- One `run()` keeps the graphics card busy for at least 4 ms. With shorter ones the card sometimes falls into a slower state, and the result jumps.
- Measuring longer or shorter must not change the result.

The storage test writes files of its own into `~/.cache/PacificBench` and deletes them again.
