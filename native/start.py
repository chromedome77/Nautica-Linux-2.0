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
    if sys.argv[1:2]==["flow"]:
        from flow import main as flow
        return flow(sys.argv[2:])
    if sys.argv[1:2]==["work"]:
        from pending_work import main as pending
        return pending(sys.argv[2:])
    if sys.argv[1:2]==["extension"]:
        from pax_tool import main as extension
        return extension(sys.argv[2:])
    parser = argparse.ArgumentParser()
    parser.add_argument("command", nargs="?", choices=("window", "terminal", "gnome", "tools", "recorder", "icons", "assistant", "login"), default="window",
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
    if options.command=="recorder":
        i=command.index("--")
        command[i:i]=["--setenv","PACIFIC_OPEN_RECORDER","1"]
    if options.command=="terminal":
        i=command.index("--")
        command[i:i]=["--setenv", "PACIFIC_OPEN_TERMINAL", "1"]
    from forecast import supervise
    import terminal_service, filepanel_service
    import traffic_service
    import firewall_service
    import network_service
    import system_service
    import dns_shield, mail_service, hardware_service, recorder_service, bluetooth_service
    import document_service, assistant_service, app_service, processes, media_service, camera_service, photo_service, sound_service, lock_service, front_service, clipboard_service, knowledge_service, windows_service, pax_service, variants_service, pilot_service
    from knowledge import Store
    from settings_channel import channel
    import ai_studio, github_service
    studio=ai_studio.Studio(Store())
    other = variants_service.Controller()
    preview=photo_service.Controller()
    apps=app_service.Controller(other)
    studio.auditor.grants=apps.grants
    board = clipboard_service.Controller(other)
    from contextlib import ExitStack
    with ExitStack() as services:
        services.enter_context(filepanel_service.session(other))
        services.enter_context(terminal_service.channel(command))
        services.enter_context(pax_service.channel(command))
        for name,controller in (
            ("player",media_service.Controller()),
            ("sound",sound_service.Controller()),
            ("lock",lock_service.Controller()),
            ("front",front_service.Controller()),
            ("clipboard",board),
            ("recorder",recorder_service.Controller(board)),
            ("camera",camera_service.Controller()),
            ("preview",preview),
            ("shield",dns_shield.Controller()),
            ("mail",mail_service.Controller(other,preview)),
            ("applications",apps),
            ("activity",processes.Controller()),
            ("assistant",assistant_service.Controller(studio.store,studio)),
            ("insights",studio),
            ("github",github_service.Controller()),
            ("knowledge",knowledge_service.Controller(studio.store,studio.trap)),
            ("windows",windows_service.Controller()),
            ("variants",other),
            ("documents",document_service.Controller(other)),
            ("traffic",traffic_service.Controller()),
            ("pilot",pilot_service.Controller()),
            ("system",system_service.Controller(updates=options.command=="window")),
            ("hardware",hardware_service.Controller()),
            ("bluetooth",bluetooth_service.Controller()),
            ("firewall",firewall_service.Controller()),
            ("network",network_service.controller()),
        ):
            services.enter_context(channel(command,name,controller))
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
