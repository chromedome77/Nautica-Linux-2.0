#!/usr/bin/python3 -I
"""Start a private Pacific desktop, or authorize one guest from a foreground TTY."""
import argparse
import os
from pathlib import Path
import sys
import time
sys.path.insert(0, str(Path(__file__).resolve().parent))
from safety import audit, finish, no_dumps
from isolation import HERE, Workspace, native_command
from registry import REGISTRY, authorize_guest, guests


def main():
    no_dumps()
    parser = argparse.ArgumentParser()
    parser.add_argument("command", nargs="?", choices=("window", "icons", "assistant", "list", "run", "login"), default="window")
    parser.add_argument("identifier", nargs="?")
    parser.add_argument("--software", action="store_true")
    options = parser.parse_args()
    if (options.command == "run") != bool(options.identifier):
        parser.error("run requires exactly one registered ID")
    if options.command == "login":
        from session import login
        return login(options.software)
    if options.command == "list":
        for app in guests():
            print(f"{app.id:12} {app.name:24} {app.toolkit}")
        return 0
    if options.command == "run":
        if not sys.stdin.isatty() or os.tcgetpgrp(0) != os.getpgrp():
            raise SystemExit("Use a foreground terminal or the Compatibility Portal")
        try:
            args = authorize_guest(options.identifier)
        except OSError:
            audit("launch_denied")
            raise SystemExit("Launch denied.") from None
        workspace = Workspace(REGISTRY[options.identifier], args)
        try:
            deadline = time.monotonic() + 8
            while (status := workspace.poll()) is None:
                if workspace.client is None and time.monotonic() > deadline:
                    raise TimeoutError("Guest compositor did not start")
                time.sleep(.1)
            return status
        finally:
            workspace.close()
    assets = HERE if (HERE/"LumenOS-Wallpaper-Dark.png").is_file() else HERE.parent/"assets"
    audit("session_started")
    command = native_command(assets, options.software, options.command=="icons", options.command=="assistant")
    from forecast import supervise
    import firewall_service
    import network_service
    import system_service
    import hardware_service
    import assistant_service, app_service, processes, media_service
    from settings_channel import channel
    with channel(command, "player", media_service.Controller()), \
            channel(command, "applications", app_service.Controller()), \
            channel(command, "activity", processes.Controller()), \
            channel(command, "assistant", assistant_service.Controller()), \
            channel(command, "system", system_service.Controller()), \
            channel(command, "hardware", hardware_service.Controller()), \
            channel(command, "firewall", firewall_service.Controller()), \
            channel(command, "network", network_service.Controller()):
        status=supervise(command,Path.home()/".local/share/pacific-native")
        audit("session_stopped" if status==0 else "session_failed")
        return status


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        audit("session_failed")
        sys.exit("Pacific-Native could not start. Check the session and private data directory.")
    except KeyboardInterrupt:
        sys.exit(130)
    finally:
        finish()
