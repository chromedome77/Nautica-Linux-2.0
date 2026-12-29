import SwiftUI

extension Companion {
    @ViewBuilder func reports(_ s:Snapshot) -> some View {
        let pages = s.journal.filter { $0.kind == "report" }
        let index = pages.firstIndex(where: { $0.at == reading }) ?? 0
        HStack {
            heading("System reports")
            Spacer()
            if !s.paused {
                button("New report",.blue) { reading=0; request("report") }
                    .disabled(!s.job.isEmpty)
            }
        }
        if s.paused || stale {
            Text(s.paused ? "Watch paused. These are earlier readings." : "The watch is overdue. Check the time on this report.")
                .foregroundColor(amber).font(.system(size:13,weight:.medium))
        }
        if pages.isEmpty {
            note("No system report yet. A new report checks this computer without sending mail or opening a website.")
        } else {
            let page=pages[index]
            HStack {
                small(timestamp(page.at)+"   /   "+page.by)
                Spacer()
                if index>0 { Button("Latest") { reading=0 } }
                if index>1 { Button("Newer") { reading=pages[index-1].at } }
                if index+1<pages.count { Button("Older") { reading=pages[index+1].at } }
            }
            VStack(alignment:.leading,spacing:7) {
                heading(page.title)
                note(page.text)
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
                .background(Color.blue.opacity(scheme == .dark ? 0.17 : 0.07)).cornerRadius(10)
            if let sections=page.sections {
                ForEach(sections.indices,id:\.self) { i in
                    heading(sections[i].title)
                    note(sections[i].text)
                    Divider()
                }
            }
            small("I check every 15 minutes while signed in. I write when issues change and at least every six hours. Journal counts cover the preceding 30 minutes of this boot. Overlapping reports can include the same event.")
            small("Gemma can select the lead, context and next check from local evidence. Fixed rules supply the readings and take over when Gemma is unavailable.")
        }
    }
}
