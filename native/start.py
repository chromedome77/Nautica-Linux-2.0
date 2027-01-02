#!/usr/bin/python3 -I
"""Start a private Pacific desktop."""
import argparse
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import naut
from host.core.safety import audit, finish, no_dumps
from host.core.isolation import HERE, native_command


def desktop_command(assets, software, icon_preview=False, assistant=False):
    from host.ai.assistant_service import answerers
    from host.desktop.session import nested_server
    return native_command(assets, software, icon_preview, assistant, models=answerers(), server=nested_server(Path.home()))


def shared_folders(home=None, there=None):
    from host.files import variants_service
    from host.apps import shared_apps
    from host.media import profile_picture, camera_service
    return variants_service.Controller(home, there, app_sources=shared_apps.copy_sources,
                                       portrait_preview=profile_picture.preview, decoder_factory=camera_service.Decoder)


def main():
    no_dumps()
    if sys.argv[1:2]==["flow"]:
        from host.desktop.flow import main as flow
        return flow(sys.argv[2:])
    if sys.argv[1:2]==["preferences"]:
        import os
        tool=HERE/"pacific-preferences"
        os.execv(tool, [str(tool),*sys.argv[2:]])
    if sys.argv[1:2]==["work"]:
        from host.ai.pending_work import main as pending
        return pending(sys.argv[2:])
    if sys.argv[1:2] in (["galley"],["hydra"]):      # its first name still works
        if sys.argv[2:3]==["checks"]:
            from host.apps.checks import main as checks
            return checks(sys.argv[3:])
        if sys.argv[2:]==["mcp"]:
            from host.apps.galley_mcp import serve
            return serve()
        from host.apps.terminal_nodes import main as galley
        return galley(sys.argv[2:])
    if sys.argv[1:2]==["extension"]:
        from host.extensions.pax_tool import main as extension
        return extension(sys.argv[2:])
    parser = argparse.ArgumentParser()
    parser.add_argument("command", nargs="?", choices=("window", "terminal", "gnome", "tools", "recorder", "icons", "assistant", "login"), default="window",
                        help="what to open; “pacific-native extension --help” is about making extensions")
    parser.add_argument("--software", action="store_true")
    parser.add_argument("--safe",action="store_true",help="start a login with simple settings and networking")
    options = parser.parse_args()
    if options.safe and options.command!="login":
        parser.error("--safe applies to login")
    if options.command == "tools":
        from host.apps.toolchain import build
        print("Pacific CLI runtime", build(Path.home()))
        return 0
    if options.command == "gnome":
        from host.apps.gnome_desktop import launch
        return launch()
    if options.command == "login":
        from host.desktop.session import login
        return login(options.software,options.safe)
    import os
    if options.command=="window" and os.getenv("PACIFIC_NATIVE_SEAT")=="1" and os.getenv("PACIFIC_SAFE_MODE"):
        from host.system.system_service import safe_outputs
        safe_outputs()
    assets = HERE if (HERE/"LumenOS-Wallpaper-Dark.png").is_file() else HERE.parent/"assets"
    audit("session_started")
    command = desktop_command(assets, options.software, options.command=="icons", options.command=="assistant")
    if options.command=="window":
        if os.getenv("PACIFIC_TEST")=="1" and os.getenv("PACIFIC_TEST_CONTROLS")=="1" and os.getenv("PACIFIC_NATIVE_SEAT")!="1":
            i=command.index("--")
            command[i:i]=["--setenv","PACIFIC_TEST_CONTROLS","1"]
    if options.command=="recorder":
        i=command.index("--")
        command[i:i]=["--setenv","PACIFIC_OPEN_RECORDER","1"]
    if options.command=="terminal":
        i=command.index("--")
        command[i:i]=["--setenv", "PACIFIC_OPEN_TERMINAL", "1"]
    from host.network.forecast import supervise
    from host.apps import terminal_service
    from host.files import filepanel_service
    from host.network import traffic_service,dashboard
    from host.network import firewall_service
    from host.network import network_service
    from host.system import system_service, storage_service, boot_service, folder_usage
    from host.network import shield_service, mail_service
    from host.system import hardware_service, bluetooth_service
    from host.media import recorder_service
    from host.files import document_service
    from host.ai import assistant_service, knowledge_service, pilot_service
    from host.apps import app_service, windows_service
    from host.system import power_service, processes
    from host.media import media_service, music_search, camera_service, photo_service, sound_service
    from host.desktop import lock_service, front_service, clipboard_service, accessibility
    from host.extensions import pax_service
    from host.ai.knowledge import Store
    from host.core.settings_channel import channel
    from host.ai import ai_studio
    from host.network import github_service
    other = shared_folders()
    studio=ai_studio.Studio(Store(),sharing=other)
    apps=app_service.Controller(other)
    studio.auditor.grant_counts=apps.grants.audit_counts
    board = clipboard_service.Controller(other)
    preview=photo_service.Controller(board)
    pilot,front=pilot_service.Controller(),front_service.Controller()
    from contextlib import ExitStack
    with ExitStack() as services:
        if options.command=="window":
            from host.core import diagnostics
            from host.system import health
            if os.getenv("PACIFIC_PROFILE") is None:
                services.enter_context(health.monitor(command))
            services.enter_context(diagnostics.monitor())
            from host.system import cleanup
            from threading import Thread
            if os.getenv("PACIFIC_TEST")!="1":
                Thread(target=cleanup.automatic,args=(Path.home(),),daemon=True).start()
        services.enter_context(accessibility.channel(command))
        services.enter_context(filepanel_service.session(other))
        services.enter_context(terminal_service.channel(command,other))
        services.enter_context(pax_service.channel(command))
        for name,controller in (
            ("player",media_service.Controller(other)),
            ("music",music_search.Controller()),
            ("sound",sound_service.Controller()),
            ("lock",lock_service.Controller()),
            ("ending",power_service.Controller()),
            ("front",front),
            ("clipboard",board),
            ("recorder",recorder_service.Controller(board)),
            ("camera",camera_service.Controller()),
            ("preview",preview),
            ("shield",shield_service.Controller()),
            ("mail",mail_service.Controller(other,preview)),
            ("applications",apps),
            ("activity",processes.Controller()),
            ("assistant",assistant_service.Controller(studio.store,studio,pilot,front,apps)),
            ("insights",studio),
            ("github",github_service.Controller(adviser=assistant_service.github_advice)),
            ("knowledge",knowledge_service.Controller(studio.store,studio.trap)),
            ("windows",windows_service.Controller()),
            ("variants",other),
            ("documents",document_service.Controller(other)),
            ("traffic",traffic_service.Controller()),
            ("throughput",dashboard.Throughput()),
            ("pilot",pilot),
            ("bootusb",boot_service.Controller()),
            ("storage",storage_service.Controller()),
            ("usage",folder_usage.Controller()),
            ("system",system_service.Controller(updates=options.command=="window")),
            ("hardware",hardware_service.Controller()),
            ("bluetooth",bluetooth_service.Controller()),
            ("firewall",firewall_service.Controller()),
            ("network",network_service.controller()),
        ):
            services.enter_context(channel(command,name,controller))
        if options.command=="window" and os.getenv("NAUTICA_SEPARATE_ACTIVITY")=="1":
            from host.desktop.monitor_window import Monitor
            services.enter_context(channel(command,"monitor",Monitor(options.software)))
            i=command.index("--")
            command[i:i]=["--setenv","PACIFIC_SEPARATE_ACTIVITY","1"]
        if options.command=="window" and os.getenv("PACIFIC_TEST")=="1" and os.getenv("NAUTICA_SEPARATE_STICKIES")=="1":
            from host.desktop.notes_window import Notes
            services.enter_context(channel(command,"notes",Notes(options.software)))
            i=command.index("--")
            command[i:i]=["--setenv","PACIFIC_SEPARATE_STICKIES","1"]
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
