import Foundation

@main struct Checks {
    static var count = 0
    static func check(_ value: Bool, _ hint: String) {
        precondition(value, hint)
        count += 1
    }

    static func main() throws {
        let address = "https://apps.example.org/Citrix/Store/discovery"
        let gateway = "https://remote.example.org"
        check(Catalog.origin("https://Remote.Example.org/\n") == gateway, "Normalize HTTPS gateway")
        check(Catalog.isParentSite("example.org", gateway: gateway), "Recognize the matching parent domain")
        check(!Catalog.isParentSite("another.example.org", gateway: gateway), "No unrelated redirects")
        check(!Catalog.isParentSite("example.org", gateway: nil), "Never guess an unknown gateway")
        for value in ["https://remote.example.org/login", "https://user@remote.example.org", "https://remote.example.org?token=secret", "http://remote.example.org"] {
            check(Catalog.origin(value) == nil, "Reject non-origin or insecure address")
        }
        check(try Catalog.address("  apps.example.org/Citrix/Store/discovery \n") == address, "Default to HTTPS")
        check(try Catalog.address("https://vpn.example.org:443") == "https://vpn.example.org:443", "Keep port")
        for invalid in ["", "user@example.org", "user:password@host.example.org", "http://apps.example.org", "app\ns.org", "javascript:alert(1)", "file:///tmp/example.org", "https://a.example.org?token=secret", "https://a.example.org/#fragment", "apps.example.org:99999"] {
            check((try? Catalog.address(invalid)) == nil, "Reject \(invalid)")
        }
        check(Catalog.stores("'\(address)' 'Name'\n\"\(address)\"\nhttps://second.example.org\tNext\n") == [address, "https://second.example.org"], "Unique addresses")
        check(Catalog.stores("").isEmpty, "Empty account")
        let text = "'Lab.Editor'\t'Editor'\t'Office'\n'Farm Desktop' 'Alex’s Desktop' 'Desktops'\n\"Teams.A\" \"Chat\" \"\"\n'Lab.Editor' 'Duplicate' ''\n"
        let items = try Catalog.resources(text)
        check(items.count == 3, "No duplicate resources")
        check(items.first?.id == "Farm Desktop", "Quoted names with spaces")
        check(items.last?.matches("office") == true, "Folder search")
        check(items.first?.matches("DEskTop") == true, "Case-insensitive search")
        check(try Catalog.resources("").isEmpty, "Empty catalog")
        check((try? Catalog.resources("service unavailable")) == nil, "Unknown output")
        check(Request.launch("A B;echo", address).arguments == ["-L", "A B;echo", address], "No shell expansion")
        check(Request.add(address).error(150).message.contains("certificate"), "Certificate errors")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let client = Client(home: temp.path)
        let config = temp.appendingPathComponent(".config/citrix-desk")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        check(client.gateway == nil, "No saved address")
        let fileURL = config.appendingPathComponent("gateway")
        try (gateway + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
        check(client.gateway == gateway, "Read only the saved origin")
        try "http://remote.example.org".write(to: fileURL, atomically: true, encoding: .utf8)
        check(client.gateway == nil, "Ignore insecure configuration")
        let util = temp.appendingPathComponent("ICAClient/linuxx64/util")
        try FileManager.default.createDirectory(at: util, withIntermediateDirectories: true)
        func executable(_ path: String, _ script: String) throws {
            try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        }
        try executable(util.path + "/storebrowse", """
          case "$1" in
          -l) echo "https://apps.example.org" ;;
          -a) echo "$2" ;;
          -E) printf "'Desk 1' 'Desktop' 'Office'\\n" ;;
          -L) [ "$2" = "Desk 1" ] && [ "$3" = "\(address)" ] || exit 247 ;;
          esac
        """)
        check(try Catalog.stores(client.query(.stores)) == ["https://apps.example.org"], "List")
        check(try Catalog.stores(client.query(.add(address))) == [address], "Add")
        check(try Catalog.resources(client.query(.browse(address))).first?.name == "Desktop", "Enumerate")
        check(try client.query(.launch("Desk 1", address)) == "", "Launch")
        check((try? client.query(.launch("Not found", address))) == nil, "Bad resource")
        try executable(client.root + "/wfica", "exit 0")
        let file = temp.appendingPathComponent("Sample file.ICA")
        try Data().write(to: file)
        check(try client.ica(file).arguments == [file.path], "ICA file with spaces")
        check((try? client.ica(util)) == nil, "Reject directory")
        check((try? client.ica(URL(string:"https://test.example.org/file.ica")!)) == nil, "Reject remote file")
        check((try? client.ica(temp.appendingPathComponent("missing.ica"))) == nil, "Reject missing file")
        fputs("\(count) checks passed\n", stderr)
    }
}
