from pathlib import Path
import sys, os,tempfile
here=Path(sys.argv[1]).resolve()
sys.path.insert(0,str(here))
import naut,start
from host.core.safety import no_dumps
no_dumps()
from host.apps import app_service,shared_apps,fedora_access,terminal_service
from host.ai import assistant_service
import numpy, pywayland, defusedxml
from pywayland.client import Display
from host.desktop import toplevel_list, toplevel_manager
from defusedxml import ElementTree
assert numpy.sum([2,3])==5 and ElementTree.fromstring("<root/>").tag=="root"
assert all(Path(m.__file__).is_relative_to(here) for m in (numpy,pywayland,defusedxml))
with tempfile.TemporaryDirectory() as tmp:
    os.environ.update(HOME=tmp,XDG_RUNTIME_DIR=tmp,XDG_CONFIG_HOME=tmp,XDG_DATA_HOME=tmp,XDG_CACHE_HOME=tmp)
    controller=app_service.Controller(start.shared_folders())
    controller.open(Path(tmp))
    controller.look(icons=True)
    response=controller.status("refresh")
    assert response.startswith("refresh") and controller.shared
    print("Linux application list loaded. Count", len(controller.shared))
