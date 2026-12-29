import SwiftUI
import AppKit

@main struct ReviewApp: App {
    var body: some Scene {
        Window("Legacy App Removal", id:"review") { Review().frame(minWidth:760,minHeight:520) }
        .defaultSize(width:940,height:688)
        .commands { CommandGroup(replacing:.appInfo) { Button("About Legacy App Removal") { about() } } }
    }
}

struct Review: View {
    @State private var audit: Inventory?
    @State private var selected = Set<String>()
    @State private var tab = "Review"
    @State private var search = ""
    @State private var message = "Checking dependencies, running apps and recovery archives…"
    @State private var busy = false
    @State private var page = 0
    @State private var snapshot = false
    private var rows: [ResultRow] {
        (audit?.rows ?? []).filter { r in
            (tab == "All" || tab == r.kind || tab == r.status || (tab == "Plan" && selected.contains(r.name))) &&
            (search.isEmpty || r.name.localizedCaseInsensitiveContains(search) || r.label.localizedCaseInsensitiveContains(search))
        }
    }
    func refresh() {
        busy = true
        selected = []; page = 0; snapshot = false
        message = "Checking dependencies, running apps and recovery archives…"
        Task {
            do {
                audit = try await Task.detached { try Audit.scan() }.value
                message = "Select only tools you no longer use. Saving a plan changes nothing."
            } catch {
                audit = try? JSONDecoder().decode(Inventory.self,from:Data(contentsOf:contents.appendingPathComponent("Resources/Inventory.json")))
                snapshot = true
                message = audit == nil ? error.localizedDescription : "Saved audit. See Documents → Legacy App Review for the script. Refresh and save require account access."
            }
            busy = false
        }
    }
    func save(_ inventory: Inventory, report: Bool) {
        let dialog = NSSavePanel()
        dialog.nameFieldStringValue = report ? "Application audit.tsv" : "Review.sh"
        dialog.title = report ? "Save the complete package audit" : "Save a review script"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let text = try report ? inventory.tsv : inventory.script(selected)
            try Data(text.utf8).write(to:url,options:.withoutOverwriting)
            message = report ? "Saved all packages to " + url.path : "Saved " + url.path + ". Run with bash for a preview. Removal needs --remove and confirmation."
        } catch { message = error.localizedDescription }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("Application review").font(.system(size:25,weight:.bold))
                    if let audit {
                        Text("\(audit.rows.count) packages   ·   \(audit.candidates.count) candidates   ·   \(audit.date.formatted(date:.abbreviated,time:.shortened))").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Refresh") { refresh() }.disabled(busy)
                Button("Export audit…") { if let audit { save(audit, report:true) } }.disabled(audit == nil || busy || snapshot)
            }
            HStack(spacing:6) {
                ForEach(["Review","Hold","UI","CLI","All","Plan"],id:\.self) { s in
                    Button(s) { tab = s; page = 0; search = "" }.disabled(tab == s)
                }
                Spacer()
                TextField("Find a package",text:$search).textFieldStyle(.roundedBorder).frame(width:190).onChange(of:search) { _ in page = 0 }
            }
            Divider()
            let visible = rows
            if visible.isEmpty {
                Spacer()
                Text(busy ? "Reading package records…" : tab == "Plan" ? "Choose packages in Review to build a plan." : "No matching packages.").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(Array(visible.dropFirst(page * 24).prefix(24))) { row in
                            line(row)
                            Divider()
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                if visible.count > 24 {
                    HStack {
                        Button("Previous") { page -= 1 }.disabled(page == 0)
                        Text("Page \(page+1) of \((visible.count+23)/24)  ·  \(visible.count) packages").foregroundStyle(.secondary)
                        Button("Next") { page += 1 }.disabled((page+1)*24 >= visible.count)
                    }
                }
            }
            Text(message).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text("\(selected.count) selected").font(.headline)
                Button("Clear") { selected = [] }.disabled(selected.isEmpty)
                Spacer()
                Primary("Save review script…") { if let audit { save(audit,report:false) } }
                    .controlSize(.large).disabled(busy || selected.isEmpty || snapshot)
            }
        }.padding(22).onAppear { if audit == nil && !busy { refresh() } }
    }
    func line(_ r: ResultRow) -> some View {
        HStack(spacing:15) {
            Text(r.kind).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary).frame(width:40)
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(r.label).font(.headline).lineLimit(1)
                    Text(r.version + (r.size.isEmpty ? "" : "   ·   "+r.size)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(r.reason).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            if r.eligible {
                Button(selected.contains(r.name) ? "Undo" : "Add") {
                    if !selected.insert(r.name).inserted { selected.remove(r.name) }
                }.disabled(busy)
            } else { Text(r.status).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical,8).padding(.horizontal,8).background(selected.contains(r.name) ? Color.blue.opacity(0.09) : Color.clear)
    }
}
