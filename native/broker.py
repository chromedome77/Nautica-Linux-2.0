"""One private, inherited channel to the packaged UI. No public listener."""
from collections import deque
from pathlib import Path
import sys
import time
sys.path.insert(0, str(Path(__file__).resolve().parent))

import naut
from host.core.safety import report
from host.core import shell_session
from host.core.registry import REGISTRY, terminal


def resolve(request):
    if request == "terminal":
        return REGISTRY["terminal"], terminal()
    raise PermissionError("Launch denied")


class LaunchBudget:
    def __init__(self):
        self.times=deque()

    def allow(self,now):
        while self.times and now-self.times[0]>=10:
            self.times.popleft()
        if len(self.times)>=5:
            return False
        self.times.append(now)
        return True


    def authorize(self,request):
        if not self.allow(time.monotonic()):
            report(b"R")
            raise PermissionError("Launch limit")
        return resolve(request)


if __name__ == "__main__":
    sys.exit(shell_session.run(LaunchBudget().authorize))
