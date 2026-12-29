import SwiftUI
import Foundation

extension Companion {
    func card(_ item:Card) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(item.title).font(.system(size:15,weight:.semibold))
                .foregroundColor(item.level=="urgent" ? .red : (item.level=="review" ? amber : .primary))
                .fixedSize(horizontal:false,vertical:true)
            note(item.detail)
            if let last=item.last { small("Last record · "+timestamp(last)) }
            if let since=item.since { small("First noticed · "+timestamp(since)) }
            small(item.step)
        }
    }

    func inspect(_ action:String) {
        let text=query.trimmingCharacters(in:.whitespacesAndNewlines)
        if action != "demo" && (text.isEmpty || text.utf8.count>1500) {
            notice="Enter one short link or package name."
            return
        }
        if action=="research" && text.range(of:"^[a-z0-9][a-z0-9._+-]{0,127}$",options:.regularExpression)==nil {
            notice="Research takes a public package name only."
            return
        }
        demonstration=action=="demo"
        result=[]
        request(action,demonstration ? "" : text)
        if text.contains("/") { query="" }
    }

    @ViewBuilder func advisor(_ s:Snapshot) -> some View {
        HStack {
            heading("Before you download")
            Spacer()
            Button("Show a drill") { inspect("demo") }.disabled(!pending.isEmpty)
        }
        HStack(spacing:8) {
            TextField("Package name or web link",text:$query)
            if s.paused { Button("Review") { inspect("review") } }
            else { button("Review",.blue) { inspect("review") } }
            Button("Research") { inspect("research") }.disabled(!pending.isEmpty || s.paused || !s.online)
        }
        small("Review checks locally without opening the link. Research sends one public package name to archlinux.org. Omit private links and login details.")
        if !result.isEmpty {
            Divider()
            HStack {
                heading(demonstration ? "Practice only · Invented events" : "Your result")
                Spacer()
                Button("Dismiss") { result=[]; demonstration=false; query="" }
            }
            ForEach(result.indices,id:\.self) { i in card(result[i]) }
        }
        Divider()
        heading("On this computer")
        small(s.recordsKnown ? "Security and journal records from the past 30 minutes, current resources and configuration checks." : "Security watch records unavailable. Other local checks appear below.")
        if s.cards.isEmpty { note("No new warnings in the available checks.") }
        ForEach(s.cards.indices,id:\.self) { i in card(s.cards[i]) }
        small("Mara checks links you enter here. She doesn’t monitor your browsing or block downloads.")
    }

    @ViewBuilder func inbox(_ s:Snapshot) -> some View {
        HStack {
            heading("Inbox")
            Spacer()
            if selected != nil { Button("Back") { selected=nil } }
            if !letters.isEmpty { Button("Hide messages") { letters=[]; selected=nil } }
            if !s.paused && !s.connected && !s.senderAddress.isEmpty {
                Button("Connect Gmail…") { setup=true }
            }
            if !s.paused && question.isEmpty {
                button("Receive",.blue) { selected=nil; letters=[]; request("inbox") }
            }
        }
        small("The latest 10 messages from your emailme account. Read-only previews stay out of memory and Gemma. Leaving this tab clears the view.")
        if let letter=selected {
            Divider()
            heading(letter.subject.isEmpty ? "Untitled" : letter.subject)
            small(letter.sender+"   ·   "+letter.date)
            note(!pending.isEmpty ? "Fetching preview…" : (letter.body.isEmpty ? "No plain text available in this preview." : letter.body))
        } else {
            ForEach(letters,id:\.uid) { letter in
                Divider()
                Button {
                    selected=letter
                    request("inbox",letter.uid)
                } label: {
                    VStack(alignment:.leading,spacing:4) {
                        Text(letter.subject.isEmpty ? "Untitled" : letter.subject).font(.system(size:14,weight:.medium)).lineLimit(1)
                        Text(letter.sender+"   ·   "+letter.date).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.buttonStyle(.plain).disabled(!pending.isEmpty || s.paused)
            }
        }
        if letters.isEmpty && s.connected {
            Divider()
            HStack {
                heading("Email Q&A")
                Spacer()
                Button(s.replies ? "Stop replies" : "Send invitation") {
                    request(s.replies ? "stopthread":"newthread")
                }.disabled(s.paused || !pending.isEmpty)
            }
            small(s.threadStatus)
        }
        if letters.isEmpty {
            Divider()
            heading("Ask Mara about this computer")
            HStack(spacing:8) {
                ForEach(s.answers,id:\.name) { item in
                    Button(item.name) { question=item.name }
                }
            }
            if let preview=s.answers.first(where: { $0.name==question }) {
                note(preview.title)
                small(preview.body)
                HStack {
                    Button("Close") { question="" }
                    Spacer()
                    if !s.paused { button("Email this answer to me",.blue) { request("answer",preview.token) } }
                }
            }
        }
        Divider()
        HStack {
            heading("Urgent email")
            Spacer()
            Button(s.email ? "Turn off email" : "Enable email") { request("email",s.email ? "off":"on") }
        }
        small(s.mailStatus)
        small("Mara sends a short text alert to yourself for a confirmed policy warning or accepted remote sign-in. At most one per category every six hours.")
    }
}
