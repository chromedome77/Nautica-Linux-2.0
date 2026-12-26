#!/usr/bin/python3 -I
"""Start a private Pacific desktop."""
import argparse
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from safety import audit, finish, no_dumps
from isolation import HERE, native_command


def main():
    no_dumps()
    if sys.argv[1:2]==["extension"]:
        from pax_tool import main as extension
        return extension(sys.argv[2:])
    parser = argparse.ArgumentParser()
    parser.add_argument("command", nargs="?", choices=("window", "terminal", "gnome", "tools", "icons", "assistant", "login"), default="window",
                        help="what to open; “pacific-native extension --help” is about making extensions")
    parser.add_argument("--software", action="store_true")
    options = parser.parse_args()
    if options.command == "tools":
        from toolchain import build
        print("Pacific CLI runtime", build(Path.home()))
        return 0
    if options.command == "gnome":
        from gnome_desktop import launch
        return launch()
    if options.command == "login":
        from session import login
        return login(options.software)
    assets = HERE if (HERE/"LumenOS-Wallpaper-Dark.png").is_file() else HERE.parent/"assets"
    audit("session_started")
    command = native_command(assets, options.software, options.command=="icons", options.command=="assistant")
    if options.command=="terminal":
        i=command.index("--")
        command[i:i]=["--setenv", "PACIFIC_OPEN_TERMINAL", "1"]
    from forecast import supervise
    import terminal_service, filepanel_service
    import firewall_service
    import network_service
    import system_service
    import hardware_service
    import assistant_service, app_service, processes, media_service, camera_service, photo_service, sound_service, lock_service, front_service, clipboard_service, knowledge_service, windows_service, pax_service, variants_service, pilot_service
    from knowledge import Store
    from settings_channel import channel
    other = variants_service.Controller()
    with filepanel_service.session(other), terminal_service.channel(command), pax_service.channel(command), channel(command, "player", media_service.Controller()), \
            channel(command, "sound", sound_service.Controller()), \
            channel(command, "lock", lock_service.Controller()), \
            channel(command, "front", front_service.Controller()), \
            channel(command, "clipboard", clipboard_service.Controller(other)), \
            channel(command, "camera", camera_service.Controller()), \
            channel(command, "preview", photo_service.Controller()), \
            channel(command, "applications", app_service.Controller(other)), \
            channel(command, "activity", processes.Controller()), \
            channel(command, "assistant", assistant_service.Controller(Store())), \
            channel(command, "knowledge", knowledge_service.Controller()), \
            channel(command, "windows", windows_service.Controller()), \
            channel(command, "variants", other), \
            channel(command, "pilot", pilot_service.Controller()), \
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
