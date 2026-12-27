"""Launch a measured instance inside a disposable Pacific test desktop."""
from pathlib import Path
import os
import sys
import time
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.core.isolation import HERE, native_command

argv=native_command(HERE.parent/"assets", "--software" in sys.argv)
at=argv.index("--")
argv[at:at]=["--setenv","PACIFIC_PROFILE","1"]
print("launch",round(time.monotonic()*1000,3),flush=True)
os.execve(argv[0],argv,{"PATH":"/usr/bin"})
