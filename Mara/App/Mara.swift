import SwiftUI
import Foundation

@main struct Mara: App {
    var body: some Scene {
        WindowGroup("Mara") { Companion() }.defaultSize(width:620, height:650)
    }
}

func timestamp(_ stamp: Int) -> String {
    guard stamp > 0 else { return "Never" }
    let f = DateFormatter()
    f.locale = Locale(identifier:"en_US")
    f.dateFormat = "MMM d, h:mm a"
    return f.string(from:Date(timeIntervalSince1970:Double(stamp)))
}

struct Companion: View {
    @Environment(\.colorScheme) var scheme
    @State var secret = ""
    @State var setup = false
    @State var reading = 0
    @State var setupNotice = ""
    @State var page = "Reports"
    @State var current: Snapshot?
    @State var previous: Data?
    @State var query = ""
    @State var result:[Card] = []
    @State var question = ""
    @State var letters:[Letter] = []
    @State var selected:Letter?
    @State var demonstration = false
    @State var draft = ""
    @State var pending = ""
    @State var sent = 0
    @State var notice = ""
    @State var confirm = ""
    @State var stale = false

    var green: Color { scheme == .dark ? Color(red:0.42,green:0.85,blue:0.67) : Color(red:0.03,green:0.45,blue:0.31) }
    var amber: Color { scheme == .dark ? Color(red:1,green:0.73,blue:0.39) : Color(red:0.65,green:0.32,blue:0.04) }

    func poll() {
        let now = Int(Date().timeIntervalSince1970)
        guard let blob = Mailbox.read() else {
            if current != nil { current = nil; previous = nil }
            return
        }
        if blob != previous {
            guard let view = try? JSONDecoder().decode(Snapshot.self,from:blob), view.version == 1 else {
                notice = "Couldn’t read the watch report."
                current = nil
                previous = nil
                return
            }
            current = view
            previous = blob
            if !pending.isEmpty && view.receipt == pending {
                if view.job=="Preparing report" { notice="Preparing a local report…"; return }
                if view.job=="Private input ready" {
                    if !secret.isEmpty && !handOff(secret,pending) { setupNotice="The private connection closed." }
                    secret=""
                    return
                }
                if setup && !view.job.isEmpty { setupNotice=view.job; return }
                if setup {
                    secret=""
                    if view.connected { setup=false; page="Inbox" }
                    else { setupNotice=view.message }
                }
                if let answer=Mailbox.take(pending) {
                    if page=="Inbox" {
                        if let first=answer.mail.first, selected != nil { selected=first }
                        else { letters=answer.mail; selected=nil }
                    }
                    if page=="Advisor" { result=answer.advice }
                }
                pending = ""
                notice = view.message
                if notice == "Saved locally." || notice.hasPrefix("Notes, themes") { draft = "" }
            }
        }
        if let view = current {
            let old = now-view.heartbeat > 2100 || view.heartbeat > now+60
            if stale != old { stale = old }
        }
        if !notice.isEmpty && pending.isEmpty && sent>0 && now-sent>12 { notice="" }
        if !pending.isEmpty && now-sent>270 {
            pending = ""
            notice = "No reply yet. Check the watch service."
        }
    }

    func request(_ action: String, _ value: String = "") {
        if !pending.isEmpty { return }
        let id = UUID().uuidString
        do {
            try Mailbox.send(id,action,value)
            pending = id
            sent = Int(Date().timeIntervalSince1970)
            notice = "Waiting for the watch…"
            confirm = ""
        } catch { notice = "Couldn’t send that request. Check the watch service." }
    }

    func button(_ label: String, _ color: Color, _ act: @escaping () -> Void) -> some View {
        Button(action:act) {
            Text(label).font(.system(size:13,weight:.medium)).foregroundColor(.white)
                .padding(.horizontal,13).padding(.vertical,6).background(color).cornerRadius(7)
        }.buttonStyle(.plain).disabled(!pending.isEmpty)
    }
    func small(_ text: String) -> some View {
        Text(text).font(.system(size:12)).foregroundStyle(.secondary)
            .fixedSize(horizontal:false,vertical:true)
    }
    func heading(_ title:String) -> some View {
        Text(title).font(.system(size:16,weight:.semibold))
    }
    func note(_ text: String) -> some View {
        Text(text).font(.system(size:14)).fixedSize(horizontal:false,vertical:true)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                Text("M").font(.system(size:24,weight:.medium)).foregroundColor(.white)
                    .frame(width:42,height:42).background(Color(red:0.32,green:0.38,blue:0.46)).cornerRadius(12)
                VStack(alignment:.leading,spacing:3) {
                    Text("Mara Reed").font(.system(size:19,weight:.semibold))
                    small("Nautica OS   /   System watch")
                }
                Spacer()
                if let s = current {
                    if s.paused { button("Resume",.blue) { request("resume") } }
                    else { Button("Pause") { request("pause") }.disabled(!pending.isEmpty) }
                }
            }.padding(.horizontal,20).padding(.vertical,15)
            HStack(spacing:4) {
                ForEach(["Reports","Watch","Advisor","Memory","Inbox","Sources"],id:\.self) { name in
                    Button {
                        if name != "Inbox" { letters=[]; selected=nil; question="" }
                        if name != "Advisor" { query=""; result=[]; demonstration=false }
                        page = name
                        confirm = ""
                        if pending.isEmpty { notice = "" }
                    } label: {
                        Text(name).font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity)
                            .padding(.vertical,6).background(Color.gray.opacity(page==name ? 0.18 : 0)).cornerRadius(7)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,16).padding(.bottom,12)
            Divider()
            if let s = current {
                ScrollView {
                    VStack(alignment:.leading,spacing:13) {
                        if page=="Watch" { watch(s) }
                        else if page=="Advisor" { advisor(s) }
                        else if page=="Inbox" { inbox(s) }
                        else if page=="Reports" { reports(s) }
                        else if page=="Memory" { memory(s) }
                        else { sources(s) }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.vertical,16)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                VStack(alignment:.leading,spacing:8) {
                    heading("Waiting for the first report")
                    note("Mara needs the local watch service. The view will refresh automatically.")
                }.padding(20)
                Spacer()
            }
            Divider()
            HStack(spacing:8) {
                if let s = current {
                    let status = s.paused ? "Paused" : (stale ? "Overdue" : (s.job.isEmpty ? "Last check" : s.job))
                    Circle().fill(s.paused ? Color.gray : (stale ? Color.orange : Color.green)).frame(width:7,height:7)
                    small(notice.isEmpty ? status+" · "+timestamp(s.heartbeat) : notice)
                    Spacer()
                    if !s.paused && notice.isEmpty { small(modelLabel(s.compute.model)+"   /") }
                    small(s.count==1 ? "1 check" : "\(s.count) checks")
                } else { small(notice.isEmpty ? "Disconnected" : notice) }
            }.padding(.horizontal,20).padding(.vertical,10)
        }.frame(minWidth:500,minHeight:430)
        .sheet(isPresented:$setup,onDismiss:{ secret=""; setupNotice="" }) { connectForm() }
        .task {
            while !Task.isCancelled {
                poll()
                try? await Task.sleep(nanoseconds:800_000_000)
            }
        }
    }

    func capacity(_ m:Compute) -> String {
        guard m.total>0 else { return "" }
        return String(format:"%.1f of %.1f GiB free",Double(m.free)/1024,Double(m.total)/1024)
    }
    func modelLabel(_ m:String) -> String {
        if m.hasPrefix("gemma4:26b") { return "Gemma 4 26B" }
        if m=="gemma4:12b" { return "Gemma 4 12B" }
        return "Fixed rules"
    }
    @ViewBuilder func watch(_ s:Snapshot) -> some View {
        HStack {
            heading(s.paused ? "Watch paused" : (stale ? "Last known state" : (s.cards.contains(where: { $0.level != "info" }) ? "Needs review" : "On watch")))
            Spacer()
            if !s.paused { button("Check now",.blue) { request("check") } }
        }
        if let card=s.cards.first, !s.paused {
            HStack {
                Text(card.title).font(.system(size:13,weight:.semibold)).foregroundColor(card.level=="urgent" ? .red : amber)
                Spacer()
                Button("Advisor") { page="Advisor"; confirm="" }
            }
        }
        if s.compute.low && !s.paused {
            Text(s.compute.reason+" "+capacity(s.compute)).font(.system(size:13,weight:.medium)).foregroundColor(amber)
        }
        if s.advice.isEmpty { small("Every 15 minutes while signed in. Changes need your review.") }
        else {
            note(s.advice)
            if s.consistent { small(s.streak==1 ? "Confirmed on a second reading." : "Present for \(s.streak) consecutive checks.") }
        }
        ForEach(s.checks,id:\.title) { row in
            VStack(alignment:.leading,spacing:3) {
                HStack {
                    Text(row.title).font(.system(size:14,weight:.medium))
                    Spacer()
                    Text(row.status=="ok" ? "Matches" : (row.status=="unknown" ? "Unverified" : (row.priority=="urgent" ? "Urgent" : "Review")))
                        .font(.system(size:12,weight:.medium))
                        .foregroundColor(row.status=="ok" ? green : (row.priority=="urgent" ? Color.red : amber))
                }
                small(row.detail)
            }
        }
        Divider()
        HStack {
            small("Reference · "+timestamp(s.accepted))
            Spacer()
            if !s.reference.isEmpty && !s.paused {
                if confirm==s.reference {
                    Button("Cancel") { confirm="" }
                    button("Replace reference",.red) { request("adopt",s.reference) }
                } else { Button("Accept reviewed changes…") { confirm=s.reference } }
            }
        }
        if !confirm.isEmpty { small("This sets the current configuration as your new comparison point.") }
        ForEach(s.events.indices,id:\.self) { i in
            small(timestamp(s.events[i].at)+"   "+s.events[i].text)
        }
    }

    @ViewBuilder func memory(_ s: Snapshot) -> some View {
        heading("What lasts")
        small("Up to 32 notes stay for a week. Only broad themes remain after that. Their weight halves every 30 days and they expire after 90 days without a mention.")
        HStack(spacing:10) {
            TextField("A thought to keep locally",text:$draft).disabled(!pending.isEmpty)
            if s.paused { Button("Save") { saveNote() }.disabled(!pending.isEmpty) }
            else { button("Save",.blue) { saveNote() } }
        }
        small("Notes and themes stay out of system reports and model requests.")
        Divider()
        heading("Themes")
        note(s.themes.isEmpty ? "No themes yet." : s.themes.joined(separator:"   ·   "))
        if confirm=="forget" {
            note("Clear all notes, themes, stories and reports? Watch history and settings stay.")
            HStack {
                Button("Cancel") { confirm="" }
                button("Clear memory",.red) { request("forget") }
            }
        } else {
            HStack {
                heading("Recent notes")
                Spacer()
                Button("Clear memory…") { confirm="forget" }.foregroundColor(.red)
            }
        }
        ForEach(s.notes.indices,id:\.self) { i in
            VStack(alignment:.leading,spacing:4) {
                small(timestamp(s.notes[i].at))
                note(s.notes[i].text)
            }
        }
        if let stories=s.stories, !stories.isEmpty {
            Divider()
            heading("Earlier fiction")
            small("Archived separately. These stories expire after seven days.")
            ForEach(stories.indices,id:\.self) { i in
                small(timestamp(stories[i].at)+"   /   "+stories[i].title)
                note(stories[i].text)
            }
        }
    }
    func saveNote() {
        let clean = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if clean.isEmpty || clean.unicodeScalars.count>240 || clean.rangeOfCharacter(from:.controlCharacters) != nil { notice = "Enter 1 to 240 characters." }
        else { request("remember",clean) }
    }

    @ViewBuilder func sources(_ s: Snapshot) -> some View {
        HStack {
            heading("Arch Linux news")
            Spacer()
            Button(s.online ? "Disable daily refresh" : "Enable daily refresh") { request("online",s.online ? "off":"on") }
        }
        small("A daily public feed at archlinux.org. Research also sends the public package name you select. No notes or inventory are included.")
        if s.news.error { note(s.news.attempted==0 ? "No refresh yet." : "Refresh failed. Any saved item below is from a previous check.") }
        if s.news.checked>0 {
            Divider()
            small("Published "+s.news.date+"   /   Checked "+timestamp(s.news.checked))
            note(s.news.title)
            if s.news.excerpt != "Arch Linux published a project news item." { note(s.news.excerpt) }
            small(s.news.url)
        }
        Divider()
        HStack {
            heading("Local watch")
            Spacer()
            Button(s.alerts ? "Mute alerts" : "Enable alerts") { request("alerts",s.alerts ? "off":"on") }
            Button(s.local ? "Turn off Gemma" : "Use Gemma") { request("local",s.local ? "off":"on") }
        }
        HStack {
            note(modelLabel(s.compute.model))
            Spacer()
            small(capacity(s.compute))
        }
        small(s.compute.reason)
        if !s.lastModel.isEmpty { small("Last completed request · "+modelLabel(s.lastModel)) }
        small("Readings refresh on each check. Steam or graphics work limits Mara to 12B. Low memory pauses model use. The watch keeps running.")
        small("I read recent system and user journal warnings, kernel memory events, failed units and Nautica security summaries. I keep counts and times. Raw log messages stay out of memory and Gemma.")
        Divider()
        heading("About Mara")
        small("Version 1.1.0 (3)   ·   User 0101 + Codex")
        note("The watch compares local settings and package lists. It can miss threats. It never installs, removes or blocks software.")
        small("Pause stops new checks, research and reports. I keep up to 28 reports and 48 watch events for seven days.")
    }
}
