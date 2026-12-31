import FoundationEssentials
import PacificNativeKit
import Glibc

// Offline diagnostics shared by the package build, installer and field checks.
// No subprocesses, app activation, networking or privilege changes.
struct Metadata: Decodable {
    let CFBundleExecutable:String
    struct View: Decodable {let Identifier,DisplayName,Icon:String}
    let PacificViews:[View]
}
func fail(_ reason:String)->Never {print("Check failed. "+reason);exit(1)}
let args=Array(CommandLine.arguments.dropFirst())
guard args.isEmpty || (args.count==2 && args[0]=="--root" && args[1].hasPrefix("/")) else {
    fail("Use pacific-native-check [--root /path/to/extracted/system]")
}
let root=(args.last ?? "")+"/usr"
let library=root+"/lib/pacific-native"
func check(_ file:String,_ permission:Int32=R_OK) {
    guard access(file,permission)==0 else {fail("Missing "+file)}
}
for dark in [false,true] {
    for contrast in [false,true] {
        let standard=Palette(dark:dark).frameTheme(contrast:contrast)
        let compact=TitleBarTheme.variants.flatMap{theme in WindowControls.allCases.map{theme.frame(dark:dark,contrast:contrast,controls:$0)}}
        for name in [standard]+compact {
        if name != standard {
            for i in 0..<3 {for state in ["idle","marked","restore"] {check(library+"/icons/"+name+"-"+String(i)+"-"+state+".png")}}
        }
        let dir=library+"/share/themes/"+name+"/labwc/"
        check(dir+"themerc")
        for part in ["close","iconify","max","max_toggled"] {
            for suffix in ["-active","-inactive","_hover-active","_hover-inactive"] {
                check(dir+part+suffix+".svg")
            }
        }
        }
    }
}
check(library+"/PacificNative",X_OK)
check(library+"/pacific-preferences",X_OK)
guard let catalog=try? PreferenceCatalog(Data(contentsOf:URL(fileURLWithPath:library+"/icons/PreferenceDefaults.plist"))),
      !catalog.fields.isEmpty else {fail("Preference defaults")}
guard let types=LaunchServices.read(library+"/icons/LaunchServices.plist"),
      types.handler("photo.AVIF")=="local.pacific.Preview",types.handler("test.pkg.tar.zst")=="local.nautica.Installer",
      types.handler("settings.plist")=="local.nautica.PlistExplorer" else {fail("Document handlers")}
check(library+"/start.py",X_OK)
check(library+"/Assistant/SOUL.md")
for name in ["app-inspection","app-test","troubleshooting"] {check(library+"/Assistant/skills/"+name+"/SKILL.md")}
check(root+"/bin/pacific-native-pilot",X_OK)
let file=URL(fileURLWithPath:library+"/Info.plist")
guard let bytes=try? Data(contentsOf:file),bytes.count<32768,
      let info=try? PropertyListDecoder().decode(Metadata.self,from:bytes),
      let release=NativeRelease(bytes),info.CFBundleExecutable=="PacificNative" else {fail("Desktop metadata")}
var ids=Set<String>()
for view in info.PacificViews {
    guard !view.Identifier.isEmpty,ids.insert(view.Identifier).inserted,
          !view.Icon.contains("/"),!view.DisplayName.isEmpty else {fail("Duplicate or invalid view")}
    check(library+"/icons/"+view.Icon+".png")
    for (width,height) in [(1024,640),(1280,720),(1440,900),(3840,2160)] {
        let work=DesktopLayout.workArea(Box(0,0,width,height),dock:52,hidden:false)
        let window=DesktopLayout.window(view.Identifier,in:work)
        guard work.intersection(window)==window else {fail(view.Identifier+" geometry")}
    }
}
guard Set(["github","files","settings","care","player","recorder","terminal","activity","textedit","stickies"]).isSubset(of:ids)
      else {fail("Incomplete desktop")}
for letters in [LetterSet.deep,.pastel] {
    for name in IconRole.apps.compactMap({letters.asset($0)}) {check(library+"/icons/"+name+".png")}
}
for name in IconRole.library where LetterSet.downloads[name]==nil {check(library+"/icons/"+name+".png")}
for name in IconRole.extensionShapes.flatMap({s in ExtensionReport.Face.colors.map{s.name+"-"+$0}})+ExtensionReport.Face.signs.values.filter({!$0.isEmpty}) {check(library+"/icons/"+name+".png")}
for part in ["Kit/libPacificNativeKit.a","Kit/PacificNativeKit.swiftmodule","icons/panes.plist","icons/characters.tsv","icons/rooms.tsv","icons/pk-reset.png",
             "icons/pref-logo.png","icons/pref-menubar.png","icons/logo-cube-large.png","icons/logo-outline-large.png",
             "icons/logo-solar.png","icons/logo-solar-large.png",
             "labwc/rc.xml","labwc/autostart","labwc/environment","labwc/menu.xml","labwc/shutdown",
             "filepanel_service.py","file_transfer.py","terminal_service.py","toolchain.py","gnome_desktop.py","GnomeDisplay.so","libpacific-pcm.so","pacific-mp3","pacific-video",
             "guest.conf","registry.py","processes.py","process_apps.py","process_control.py","process_devices.py","app_service.py","app_sandbox.py","spaces.py","space_keys.py","spaces_inside.py","github_service.py","github_repos.py","security_audit.py","svg_guard.py","default_apps.py","shared_apps.py","fullscreen.py","media_service.py","spatial_audio.py","audio_devices.py","audio_clip.py","recorder_service.py","windows_audio.py","sound_service.py","sounds/pebble.wav","broker.py",
             "photo_gpu.py","isolation.py","session.py","restrict.py","hardware_service.py","bluetooth_service.py","firewall_service.py","firewalld_model.py","flow.py","traffic_service.py","traffic_sources.py",
             "settings_channel.py","pending_work.py","assistant_service.py","ai_files.py","ai_decode.py","ai_studio.py","security_watch.py","router_kit.py","pax_format.py","pax_store.py","pax_box.py","pax_client.py","pax_service.py","pax_tool.py",
             "extensions/Temperature.pax/Info.plist","extensions/Temperature.pax/Main.py","system_service.py","storage_service.py","folder_usage.py","disk_edit.py","boot_media.py","boot_service.py","report_facts.py","arch_updates.py","network_service.py","safety.py","ufw_model.py",
             "LumenOS-Wallpaper-Light.png","LumenOS-Wallpaper-Dark.png"] {check(library+"/"+part)}
check(library+"/share/xdg-desktop-portal/portals/pacificnative.portal")
check(library+"/share/xdg-desktop-portal/pacificnative-portals.conf")
let session=root+"/share/wayland-sessions/pacific-native.desktop"
guard let entry=try? String(contentsOfFile:session,encoding:.utf8),
      entry.split(separator:"\n").contains("Exec=/usr/bin/pacific-native login") else {fail("Wayland entry")}
print("Pacific-Native "+release.package+" · \(ids.count) Swift views · assets, layout, broker and Wayland files passed.")
