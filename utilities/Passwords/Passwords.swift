import SwiftUI
import AppKit

@main struct PasswordApp: App {
    var body: some Scene {
        Window("Passwords and Keys Swift",id:"passwords") { Vault().frame(minWidth:690,minHeight:450) }
        .defaultSize(width:870,height:570)
        .commands { CommandGroup(replacing:.appInfo) { Button("About Passwords and Keys Swift") { about() } } }
    }
}

func publicKeys() throws -> [String] {
    let folder = home.appendingPathComponent(".ssh")
    var keys = [String]()
    if FileManager.default.fileExists(atPath:folder.path) {
        for u in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where u.pathExtension=="pub" {
            guard let v = try? u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]), v.isRegularFile == true,v.isSymbolicLink == false,(v.fileSize ?? 0)<65536 else { continue }
            if let data = try? command("/usr/bin/ssh-keygen",["-l","-f",u.path]) {
                let fields = String(decoding:data,as:UTF8.self).split(separator:" ")
                if fields.count>1 { keys.append("SSH   ·   "+u.lastPathComponent+"\n"+fields[1]) }
            }
        }
    }
    if FileManager.default.fileExists(atPath:home.path+"/.gnupg/pubring.kbx") {
        let data = try command("/usr/bin/gpg",["--no-options","--batch","--no-autostart","--no-auto-check-trustdb","--with-colons","--list-keys"])
        for line in String(decoding:data,as:UTF8.self).split(separator:"\n") where line.hasPrefix("fpr:") {
            let fields = line.split(separator:":",omittingEmptySubsequences:false)
            if fields.count>9 { keys.append("OpenPGP\n"+fields[9]) }
        }
    }
    return keys.sorted()
}

struct Vault: View {
    @State private var items = [Item]()
    @State private var keys = [String]()
    @State private var screen = "Home"
    @State private var search = ""
    @State private var title = ""
    @State private var password = ""
    @State private var revealed = ""
    @State private var message = ""
    @State private var picked: Item?
    @State private var busy = false
    @State private var generation = UUID()
    @State private var page = 0

    func hide() { generation = UUID(); revealed = ""; password = "" }
    func close() {
        hide(); screen = "Home"; items = []; keys = []; title = ""; search = ""; picked = nil; message = ""; page = 0
    }
    func load(_ passwords: Bool) {
        close()
        busy = true
        Task {
            do {
                if passwords {
                    items = try await Task.detached {
                        try JSONDecoder().decode([Item].self,from:command(helper("keyring"),["list"])).sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
                    }.value
                    screen = "Passwords"
                } else {
                    keys = try await Task.detached { try publicKeys() }.value
                    screen = "Public keys"
                }
            } catch { message = error.localizedDescription }
            busy = false
        }
    }
    func reveal(_ item: Item) {
        hide()
        let token = generation
        busy = true
        Task {
            defer { busy = false }
            do {
                let data = try await Task.detached { try command(helper("keyring"),["reveal",item.id,String(item.modified)],limit:4096) }.value
                guard token==generation else { return }
                picked = item; revealed = String(decoding:data,as:UTF8.self)
                DispatchQueue.main.asyncAfter(deadline:.now()+12) { if token == generation { hide() } }
            } catch { message = error.localizedDescription }
        }
    }
    func save() {
        let args = picked.map { ["change",$0.id,String($0.modified)] } ?? ["add",title]
        let input = Data(password.utf8)
        hide(); busy = true
        Task {
            do {
                _ = try await Task.detached { try command(helper("keyring"),args,input:input) }.value
                load(true)
            } catch { message = error.localizedDescription; busy = false }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(screen=="Home" ? "Passwords and Keys" : screen).font(.system(size:23,weight:.bold))
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if screen != "Home" { Button("Close view") { close() }.disabled(busy) }
                if screen == "Passwords" { Primary("Add password…") { hide(); title = ""; picked = nil; screen = "New password"; message = "" }.disabled(busy) }
            }
            Divider()
            if screen == "Home" {
                Spacer()
                VStack(spacing:16) {
                    Image(systemName:"lock.fill").font(.system(size:48)).foregroundStyle(.blue)
                    Text("Your account keyring").font(.title2)
                    Text("View saved labels first. Reveal one unlocked text password for 12 seconds.").foregroundStyle(.secondary)
                    HStack(spacing:12) {
                        Button("Public keys") { load(false) }.controlSize(.large)
                        Primary("View passwords") { load(true) }.controlSize(.large)
                    }.disabled(busy)
                }.frame(maxWidth:.infinity)
                Spacer()
            } else if screen == "Passwords" { passwordList }
            else if screen == "Public keys" {
                Text("Public SSH and OpenPGP fingerprints").font(.headline)
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        if keys.isEmpty { Text("No public keys found in this account.") }
                        ForEach(Array(keys.enumerated()),id:\.offset) { _,key in Text(key).font(.system(size:13,design:.monospaced)); Divider() }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:.infinity)
            } else {
                Text("Saved in the desktop keyring. Use a distinct label for each account.").foregroundStyle(.secondary)
                TextField("Label",text:$title).textFieldStyle(.roundedBorder).disabled(picked != nil)
                SecureField("New password",text:$password).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Cancel") { load(true) }.disabled(busy)
                    Primary(picked == nil ? "Save password" : "Update password") { save() }.disabled(busy || title.isEmpty || password.isEmpty || password.utf8.count>4096)
                }
                Spacer()
            }
            Divider()
            Text(message.isEmpty ? "The app can update only the passwords it created. Private keys stay with their existing tools." : message)
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(24).onDisappear { close() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in hide() }
    }
    private var passwordList: some View {
        VStack(spacing:12) {
            TextField("Find a label",text:$search).textFieldStyle(.roundedBorder).onChange(of:search) { _ in hide(); page = 0 }
            let results = items.filter { search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) }
            ScrollView {
                VStack(spacing:10) {
                    if results.isEmpty { Text("No matching passwords.").foregroundStyle(.secondary) }
                    ForEach(Array(results.dropFirst(page*30).prefix(30))) { item in
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text(item.label).font(.headline).lineLimit(1)
                                Text(item.collection).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.locked { Text("Locked").foregroundStyle(.secondary) }
                            else {
                                if item.owned {
                                    Button("Change…") { hide(); picked = item; title = item.label; screen = "Change password"; message = "" }
                                }
                                if picked?.id==item.id && !revealed.isEmpty { Button("Hide") { hide() } }
                                else { Button("Reveal") { reveal(item) } }
                            }
                        }.disabled(busy)
                        if picked?.id==item.id && !revealed.isEmpty {
                            Text(revealed).font(.system(size:15,design:.monospaced)).fixedSize(horizontal:false,vertical:true)
                        }
                        Divider()
                    }
                }.frame(maxWidth:.infinity)
            }.frame(maxHeight:.infinity)
            if results.count>30 {
                HStack {
                    Button("Previous") { hide(); page -= 1 }.disabled(page == 0)
                    Text("Page \(page+1) of \((results.count+29)/30)")
                    Button("Next") { hide(); page += 1 }.disabled((page+1)*30 >= results.count)
                }
            }
        }
    }
}
