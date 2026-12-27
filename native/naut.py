#!/usr/bin/python3 -I
"""The interpreter for the modules of the system. The language is Python; only the loading is ours.
Each layer in host/ has an ending of its own, see ENDINGS, so a file name alone says what it is for.

    import naut                         afterwards “from host.core import safety” finds host/core/safety.ncore
    naut.py FILE [ARGUMENT…]            runs one module as a program, with the layers in reach
    OLDNAME.py, as a link to this       is what a session from before 0.4.0-78 starts or imports. It gets the module of that name.

When modules get compiled, their loader goes first in the list below. Nothing else has to know."""
from importlib import import_module
from importlib.machinery import FileFinder, SourceFileLoader
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent
LAYERS = str(ROOT/"host")
ENDINGS = {"core": ".ncore", "files": ".nfiles", "network": ".nnet", "media": ".nmedia", "system": ".nsys",
           "ai": ".nai", "desktop": ".ndesk", "apps": ".napp", "extensions": ".npax"}       # from the lowest layer to the highest


def finder(path):
    # Every other folder stays with Python's own finder. runpy also asks about the program file itself, which is none.
    if path != LAYERS and not path.startswith(LAYERS+"/") or not Path(path).is_dir():
        raise ImportError
    return FileFinder(path, (SourceFileLoader, [ENDINGS.get(Path(path).name, ".py"), ".py"]))


def module(name):
    """The file of a module, by its name alone. test_layers keeps the names unique."""
    return next((file for layer, ending in ENDINGS.items() if (file := ROOT/"host"/layer/(name+ending)).is_file()), None)


def main():
    called = Path(sys.argv[0])
    if called.name != "naut.py":
        file = module(called.stem)
    else:
        file = Path(sys.argv[1]) if len(sys.argv) > 1 else None
        del sys.argv[1:2]
    if file is None or file.suffix not in ENDINGS.values() or not file.is_file():
        sys.exit("Usage: naut.py FILE [ARGUMENT…], with a module of the system")
    import runpy
    sys.argv[0] = str(file)
    runpy.run_path(str(file), run_name="__main__")


if __name__ in ("__main__", "naut"):
    if str(ROOT) not in sys.path:
        sys.path.insert(0, str(ROOT))
    if __name__ == "__main__":
        sys.modules["naut"] = sys.modules["__main__"]
    sys.path_hooks.insert(0, finder)
    for known in [p for p in sys.path_importer_cache if p.startswith(LAYERS)]:
        del sys.path_importer_cache[known]
    if __name__ == "__main__":
        main()
else:
    import naut
    sys.modules[__name__] = import_module(".".join(naut.module(__name__).relative_to(ROOT).with_suffix("").parts))
