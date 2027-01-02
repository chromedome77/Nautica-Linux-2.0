// One result per destination. The matching phrase explains why a pane was found.
struct SettingsSearch {
    struct Match {
        let row:[String], detail:String
    }
    private struct Entry {
        let row:[String], title:String, topics:[(label:String,key:String)]
    }
    private let entries:[Entry]
    private static func key(_ text:String)->String {
        text.lowercased().filter{$0.isLetter || $0.isNumber}
    }
    init(_ rows:[[String]],hidden:Set<String>=[]) {
        entries=rows.filter{$0.count>=3}.map{row in
            let labels=(Self.topics[row[0]] ?? "").split(separator:"|").map(String.init)+SettingsModule.topics(for:row[0],hidden:hidden)
            return Entry(row:row,title:Self.key(row[1]),topics:labels.map{($0,Self.key($0))})
        }
    }
    func matches(_ query:String)->[Match] {
        let terms=query.split(whereSeparator:{$0.isWhitespace}).map{Self.key(String($0))}.filter{!$0.isEmpty && $0 != "and"}
        guard !terms.isEmpty else {return []}
        let phrase=terms.joined()
        var found=[(rank:Int,match:Match)]()
        for entry in entries {
            let rest=terms.filter{!entry.title.contains($0)}
            if rest.isEmpty {
                let rank=entry.title==phrase ? 0:entry.title.hasPrefix(phrase) ? 1:2
                found.append((rank,Match(row:entry.row,detail:"")))
                continue
            }
            var best=6
            var detail=""
            for topic in entry.topics where rest.allSatisfy({topic.key.contains($0)}) {
                let rank=topic.key==phrase ? 3:topic.key.hasPrefix(phrase) ? 4:5
                if rank<best {best=rank;detail=topic.label}
            }
            if !detail.isEmpty {found.append((best,Match(row:entry.row,detail:detail)))}
        }
        return found.sorted{$0.rank<$1.rank}.map(\.match)
    }

    static let fontTopics=["System Font","Font size","Text size","Font weight","Noto Sans","Noto Serif","Inter font","Bold text"]
    private static let topics=[
        "general":"Customize Settings|Show Pages|Hide Pages|Customize Sidebar",
        "wifi":"Wireless networks|SSID|Password|Auto-join",
        "bluetooth":"Paired devices|Wireless devices|Nearby devices|My devices|Scan|Pair",
        "network":"Ethernet|IP address|IPv4|IPv6|TCP/IP|DNS|Router|DHCP|MTU|Proxy|Proxies|Bridge|VLAN|Hardware|802.1X|WINS",
        "vpn":"WireGuard|OpenVPN|Proxy|NextDNS|Control D|DNS Shield|DNS over TLS",
        "energy":"Battery|Power source|Low Power Mode|Screen lock|Idle timeout|Lock screen background|Lock screen clock size|Lock screen time format",
        "defaults":"Default applications|Default web browser|Default browser|Email|File manager|Finder folders|Text editor|Documents|Images and pictures|Music and audio|Video|PDF|Archives|Open With|File associations|File handlers|File extensions|Add association|Reset All",
        "accessibility":"Reduce transparency|Increase contrast|Reduce motion|Tinted preview|Moving windows|Drag performance|Vision|Input",
        "appearance":fontTopics.joined(separator:"|")+"|Styles|Cursor|Cursor theme|Icon theme|Pointer theme|Widget theme|Spotlight theme|Glass widgets|Ink widgets|Ink widget theme|Glass Spotlight|Dark mode|Light mode|Accent color|Dock theme|Title bar theme|Saved bar themes|Desktop themes|Saved desktop themes|Window button spacing|Title bar icons|Tool spacing|Window controls|Window button size|Title bar button size|Action button size|Close minimize zoom|Frame color picker|Active window stroke|Foreground window border|Dark to light|Acrylic transparency|Custom color|Neutral frame color|Gray Acrylic|Ocean|Lagoon|Sage|Honey|Rose|Iris|Graphite|Crystal|Solid|Minimal|Classic|Monochrome icons|Icon Studio|Letter icons|Icon manager|Preview looks|Folder tags|Blur|Transparency|Shade",
        "controlcenter":"Control Center modules|Show in Menu Bar|Show When Active|Stage Manager|Now Playing|Focus",
        "menubar":"Top bar|Status icons|Icon spacing|Saved themes|Bar themes|Menu spacing|Clock|Control Center|Widgets|Spotlight|Menu bar background|Menu bar blur|Tint|Black|White|Transparency|Opacity|Customize items|Virtual desktops|Spaces|Allow in Menu Bar|Menu Bar Stats|Bluetooth batteries",
        "logo":"Menu bar logo|Custom picture|PNG|Silver cube|Sunset cube|Outline cube|Star|Heart|Leaf|Bolt|Pulse|Moving gradient|Animated logos|Aurora|Prism Cube|Solar Bloom",
        "dock":"Edit desktop widgets|Widget Gallery|Dock size|Magnification|Position on screen|Automatically hide and show the Dock|Downloads stack|Fan|Grid|List|Stage Manager|Hot corners|Show all windows|Desktop icons|Icon size|Window previews on hover|Native only apps|Swift|Spotlight",
        "displays":"DPI|Display scaling|Larger Text|More Space|Monitor|Brightness|Refresh rate|Adaptive sync|Variable refresh|VRR|Resolution|Rotation|Scale|Night Shift|Screen arrangement",
        "wallpaper":"Desktop background|Background|Choose a picture|Collections|Solid colors|Custom wallpaper color",
        "screenshots":"Screen capture|Screenshot tools|Timer|Saved pictures|Save to|Floating thumbnail|Remember last selection|Keyboard shortcuts|Clipboard|Print Screen|Window capture|Screenshot notifications",
        "notifications":"Focus|Do Not Disturb|Notification Center|Message buttons|Banner position",
        "sound":"Volume|Mute|Audio|Speaker|Headset|Microphone input|Output device|Alert sounds|Sound effects|Feedback",
        "games":"Gaming|Steam|Vulkan|GameMode|Drivers|Graphics",
        "privacy":"Recent files|Firewall|Microphone permissions|System audio recording|Recorder|App permissions",
        "ai":"Assistant|Ollama|Claude|Codex|Model|Questions|Memory|Knowledge|Facts|Remember conversations",
        "windows":"Wine|EXE|MSI|Programs|Games|Compatibility|Setup|Install",
        "email":"Mail|Gmail|Google app password|Share|Send email",
        "users":"Profile picture|Account photo|Avatar|Local accounts|Sign in|Add user|Change password|Login shell|Administrators",
        "keyboard":"Key repeat rate|Delay until repeat|Keyboard layout|Input",
        "shortcuts":"Finder shortcuts|Keyboard commands|Search|Switch apps|Show Desktop|Quick Look|New Folder",
        "mouse":"Natural scrolling|Swap buttons|Pointer|Pointer style|Cursor theme|Mouse cursor|Grab hand|Double-click interval|Tracking",
        "docktheme":"Dock icons|Icon set|Dock background|Dock texture|Dock theme",
        "traffic":"IP addresses|Auto Resolve|Host names|Live traffic|Firewall history|Connections|Blocked ports|TCP|UDP|DNS|Security monitoring|Suspicious activity",
        "firewall":"UFW|Network ports|Rules|Incoming connections|Block|Allow|SSH",
        "about":"System Report|Hardware|Processor|Model|LumenOS|Memory|Graphics|Kernel|Nautica OS",
        "update":"Packages|Pacman repositories|Paused updates|Uninstall package|Version|Updates|Patch review|Desktop check|AI assistant|Claude|Codex|Allow desktop control|Access",
        "storage":"Auto clear caches|Automatically clear old app caches|Cleanup|Disk space|Capacity|Available|Trash|Documents|Largest Folders|Folder Sizes|Scan Folders",
        "login":"Open at Login|Autostart|Startup apps|Background items",
        "appaccess":"Clipboard|Share clipboard between apps|Copy and paste|Direct GPU|Direct GPU and Network|Local network only|Internet only|Revoke access|App activity|Network access|Internet access|Graphics apps|GPU permissions|Hardware acceleration|CUDA|OptiX|Cycles|Graphics card|App permissions",
        "apps":"App exceptions|Uninstall|Package repositories|Compatibility|Swift|Linux|Steam|mpv|Blender|Citrix|Browser|Photos|RAW editor|Camera|Image Capture|Disk Utility|Keychain|Passwords|Console logs|Downloads access|My Files access|Account access",
        "extensions":"Modules|Widgets|Control Center|PAX|Add-ons|Helpers|Permissions|Temperature",
        "datetime":"Clock|Time zone|Time format",
        "language":"First day of the week|Temperature|Locale|Menu bar date",
        "sharing":"LAN sharing|LAN network sharing|Nautica Link|SSH tunnel|KDE Connect|Phone|Paired devices|Pacific-Hybrid|Files and folders|Finder|Network share|Read|Write|Variants"
    ]
}
