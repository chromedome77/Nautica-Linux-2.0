import AppKit
import Foundation

extension NSColor {
    convenience init(_ rgb:Int) {
        self.init(srgbRed:CGFloat(rgb>>16&255)/255,green:CGFloat(rgb>>8&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
}
@MainActor extension Board {
    var pageSize:Int {max(1,Int((bounds.height-((page == .changes || page == .assistant) ? 265:210))/57))}
    var lineCount:Int {max(1,Int((bounds.height-221)/19))}
    var lines:[String] {
        let n=max(20,Int((bounds.width-315)/8))
        return preview.components(separatedBy:"\n").flatMap { line -> [String] in
            var rest=line[...], result=[String]()
            while rest.count>n {result.append(String(rest.prefix(n)));rest=rest.dropFirst(n)}
            return result+[String(rest)]
        }
    }
    func paint(_ rect:NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        let dark=NSApp._isDark, w=bounds.width,h=bounds.height
        let ink=NSColor(dark ? 0xf2f6ff:0x172945),muted=NSColor(dark ? 0xacbcd3:0x5b7089),paper=NSColor(dark ? 0x182333:0xffffff)
        let fog=NSColor(dark ? 0x223046:0xf1f5fa),ocean=NSColor(0x1166e7),blue=NSColor(dark ? 0x8ec4ff:0x185fcd)
        let white=NSColor(0xffffff),mist=NSColor(0xb5c9e6),mint=NSColor(0x55e3ca),navy=NSColor(0x102139)
        hits=[]
        func box(_ x:CGFloat,_ y:CGFloat,_ wide:CGFloat,_ tall:CGFloat)->CGRect {CGRect(x:x,y:y,width:wide,height:tall)}
        func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,_ width:CGFloat=200,_ bold:Bool=false) {
            let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            c._text(text.replacingOccurrences(of:"\n",with:" "),font,color,x:x,baseline:y+font._drop,width:max(1,width))
        }
        func face(_ text:String, _ r:CGRect, _ primary:Bool, _ active:Bool, red:Bool=false) {
            let danger=NSColor(dark ? 0xfe777c:0xbf2834)
            c._fill(r,!active ? fog:red ? danger:primary ? ocean:fog,radius:8)
            let f=NSFont.systemFont(ofSize:13,weight:.semibold)
            c._text(text,f,!active ? muted:primary || red ? white:ink,x:r.midX,baseline:r.midY+f._drop,width:r.width-6,align:.center)
        }
        func button(_ text:String,_ x:CGFloat,_ y:CGFloat,_ wide:CGFloat,_ primary:Bool=false,red:Bool=false,enabled:Bool=true,_ action:@escaping()->Void) {
            let r=box(x,y,wide,31)
            let active=enabled && !busy
            face(text,r,primary,active,red:red)
            if active {hits.append((r,action))}
        }
        c._fill(bounds,paper)
        c._fill(box(0,0,226,h),navy)
        c._fill(box(20,24,43,43),NSColor(0x224475),radius:13)
        let points=[CGPoint(x:33,y:36),CGPoint(x:33,y:55),CGPoint(x:48,y:45),CGPoint(x:48,y:35)]
        c._line(points,mint,width:2.8,round:true)
        for i in [0,1,3] {c._fill(box(points[i].x-4,points[i].y-4,8,8),i==1 ? white:mint,radius:4)}
        label("GitHub Manager",74,37,16,white,148,true)
        label("N A U T I C A   O S",74,56,10,mint,146,true)
        hits.append((box(20,24,190,45),{Manager.showAbout()}))
        label("WORKSPACE",23,100,11,mist,169,true)
        for (i,item) in Page.allCases.enumerated() {
            let r=Self.tabRect(i), y=r.minY
            if page==item { c._fill(r,NSColor(0x254469),radius:9); c._fill(box(13,y+8,3,19),mint,radius:2) }
            let color=page==item ? white:mist
            if let icon=NSImage(systemSymbolName:item.symbol,accessibilityDescription:item.rawValue) {
                icon._draw(box(27,y+9,17,17),[Double(color.redComponent),Double(color.greenComponent),Double(color.blueComponent),1])
            } else {c._fill(box(31,y+14,8,8),mist,radius:4)}
            label(item.rawValue,56,y+18,14,color,152,page==item)
        }
        c._fill(box(22,446,182,1),NSColor(0x2e4462))
        label("RECENT FOLDERS",23,470,11,mist,173,true)
        for (i,path) in recent.prefix(max(0,Int((h-541)/27))).enumerated() {
            let y=498+CGFloat(i)*27
            c._fill(box(25,y-3,7,7),path==repo?.folder ? mint:mist,radius:4)
            label(URL(fileURLWithPath:path).lastPathComponent,44,y,13,white,158)
            hits.append((box(20,y-13,185,26),{self.open(path)}))
        }
        face("＋   Open Folder",openRect,false,session?.command(.open)?.enabled == true)
        let main=w-282
        let cloud=page == .cloud
        let name=cloud ? "GitHub" : repo.map{URL(fileURLWithPath:$0.folder).lastPathComponent} ?? "Local workspace"
        label(name,254,32,21,ink,main-295,true)
        label(cloud ? "All accessible repositories" : repo==nil ? "Open a project or browse GitHub" : "⑂  "+branch,255,58,13,muted,main-300)
        if let action=session?.command(.refresh) { face(action.title,refreshRect,cloud,action.enabled) }
        c._fill(box(226,81,w-226,1),fog)
        let local=page != .cloud && page != .assistant
        let hasInput=preview.isEmpty && (page == .assistant || (page == .changes && repo != nil))
        input.isHidden = !hasInput
        search.isHidden = !preview.isEmpty || managed != nil
        verification.isHidden = operation.isEmpty
        if let row=managed,let project=row.cloud {
            button("‹  My repositories",254,103,155){self.manage(nil)}
            label(row.mark,w-121,119,12,blue,94,true)
            let title=Array(row.label)
            let chars=max(26,Int(main/14))
            for i in stride(from:0,to:title.count,by:chars) {
                label(String(title.dropFirst(i).prefix(chars)),254,166+CGFloat(i/chars)*18,16,ink,main,true)
            }
            if operation.isEmpty {
                label(row.detail,254,225,13,muted,main)
                let bridge=CloudRepository.available
                button("Download ZIP",254,266,148,true,enabled:bridge){self.cloudAction("download")}
                button("Clone…",412,266,94){self.clone(row)}
                button("Open online",516,266,112){if let url=URL(string:row.key){NSWorkspace.shared.open(url)}}
                if project.admin {
                    button("GitHub settings",638,266,145){if let url=URL(string:row.key+"/settings"){NSWorkspace.shared.open(url)}}
                }
                label("ZIP saves the default branch in ~/Downloads. Clone includes Git history.",254,313,12,muted,main)
                c._fill(box(254,339,main,1),fog)
                label("Repository settings",254,367,17,ink,main,true)
                let detail = !bridge ? "Update Nautica Native to use these controls, or open GitHub settings." :
                    !project.admin ? "Only repository administrators can change these settings." :
                    !project.editable ? "GitHub restricts visibility changes for archives and forks." :
                    "These changes apply to GitHub. You’ll confirm the full repository name."
                label(detail,254,392,13,muted,main)
                button("Make Private…",254,413,144,enabled:bridge && project.permits("private")){self.manage(row,"private")}
                button("Make Public…",409,413,144,enabled:bridge && project.permits("public")){self.manage(row,"public")}
                if project.admin {
                    button("Delete…",w-136,413,108,red:true,enabled:bridge){self.manage(row,"delete")}
                }
            } else {
                let remove=operation=="delete",publish=operation=="public"
                let action=remove ? "Delete":publish ? "Make Public":"Make Private"
                label(action+"?",274,238,19,ink,main-40,true)
                let lines=remove ? ["This removes the GitHub repository, issues, settings and releases.","Recovery may be impossible. Local folders stay in place."] :
                    publish ? ["Anyone can copy the code, history and Actions logs. Check for secrets.","Stars and watchers may be lost."] :
                    ["Existing copies and public forks may stay public.","Stars and watchers may be lost. Access and features can change."]
                for (i,line) in lines.enumerated(){label(line,274,269+CGFloat(i)*20,13,ink,main-40)}
                label("Type the exact owner/name shown above to confirm.",274,325,13,muted,main-40,true)
                button("Cancel",274,404,104){self.manage(row)}
                button(action,w-208,404,160,red:true,enabled:verification.stringValue==row.label){self.cloudAction(self.operation)}
            }
            let status=warning.isEmpty ? notice:warning
            for i in 0..<3 {
                let count=Int(main/8)
                label(String(status.dropFirst(i*count).prefix(count)),254,h-65+CGFloat(i)*20,12,warning.isEmpty ? muted:NSColor(0xda5259),main,true)
            }
            return
        }
        if !preview.isEmpty {
            label(selected,254,117,16,ink,main-110,true)
            button("Back",w-118,100,90){self.preview="";self.offset=0}
            c._fill(box(254,152,main,h-202),NSColor(0x0e2034),radius:13)
            let text=lines
            offset=min(offset,max(0,text.count-lineCount))
            for (i,line) in text.dropFirst(offset).prefix(lineCount).enumerated() {
                let color=line.hasPrefix("+") ? mint:line.hasPrefix("-") ? NSColor(0xffadac):mist
                label(line,270,173+CGFloat(i)*19,12,color,main-34)
            }
            label("Lines \(offset+1) – \(min(text.count,offset+lineCount)) of \(text.count)",254,h-22,12,muted,main)
            return
        }
        label(page.rawValue,254,114,23,ink,230,true)
        if local && repo == nil {
            let top=h/2-127
            c._fill(box(254,top,main,247),fog,radius:18)
            let route=[(0,0),(76,0),(138,-34),(224,-34),(290,0),(418,0)]
            let pts=route.map{CGPoint(x:284+CGFloat($0.0),y:top+71+CGFloat($0.1))}
            c._line([pts.first!,pts.last!],muted,width:1.5,round:true)
            c._line(pts,blue,width:3,round:true)
            for (i,p) in pts.enumerated() {
                c._fill(box(p.x-7,p.y-7,14,14),i==3 ? NSColor(0x0ea78d):blue,radius:7)
                c._fill(box(p.x-3,p.y-3,6,6),paper,radius:3)
            }
            label("Start with a repository",284,top+116,24,ink,main-50,true)
            label("Review a trusted local folder, or clone a project from GitHub.",284,top+148,14,muted,main-45)
            button("Open a folder…",284,top+183,143,true){self.session?.send(.open)}
            button("My repositories   →",444,top+183,157){self.session?.send(.show(.cloud))}
        } else {
            if page == .changes {
                button("Pull",w-202,100,76){if self.confirm("Pull this branch?","Fast-forward only. Local changes must be committed first.","Pull"){self.modify(["pull","--ff-only"],"Up to date",clean:true)}}
                button("Push…",w-116,100,88){self.publish()}
            }
            if page == .assistant {
                button("Setup guide",w-151,100,123){ self.selected="Connect AI";self.offset=0;self.preview=guide }
            }
            if cloud {
                for (i,entry) in [("All",""),("Private","PRIVATE"),("Public","PUBLIC")].enumerated() {
                    button((visibility==entry.1 ? "✓ ":"")+entry.0,w-306+CGFloat(i)*94,99,90){
                        self.visibility=entry.1;self.offset=0
                    }
                }
            }
            let matches=list
            offset=min(offset,max(0,matches.count-pageSize))
            let hint=page == .assistant ? (model.isEmpty ? "Choose a provider below. Open Setup guide for sign-in and local models.":"Connected  ·  "+model) :
                page == .cloud ? "Select a repository to download, clone or change its settings." :
                page == .changes ? "Select a file to review its patch. Commit includes all staged changes." :
                page == .history ? "Select a commit to review its patch." :
                page == .branches ? "Select a branch to switch your working tree." : "Open a result on GitHub to review it or take action."
            label(hint,254,149,13,muted,main-98)
            label(matches.isEmpty ? "0 results":"\(offset+1)–\(min(offset+pageSize,matches.count)) / \(matches.count)",w-115,149,12,muted,96,true)
            if matches.isEmpty {
                let prompt=busy ? "Loading…" : !warning.isEmpty ? "Unable to open this view" : !search.stringValue.isEmpty ? "No matches" : page == .changes ? "Working tree clean" : page == .assistant ? "Open Setup guide to connect your first provider." : "No items to display"
                label(prompt,256,215,17,ink,main,true)
                if !warning.isEmpty {
                    label(String(warning.prefix(88)),256,248,13,muted,main)
                    label((page == .cloud || !local) ? "Run gh auth login in Terminal if needed, then try again." : "Check the folder and try Refresh.",256,275,13,muted,main)
                }
            }
            for (i,row) in matches.dropFirst(offset).prefix(pageSize).enumerated() {
                let y=173+CGFloat(i)*57
                let tone=NSColor(["failure","Deleted","Conflict"].contains(row.mark) || row.detail=="Deleted" ? 0xe55f6b : ["success","Current","PUBLIC"].contains(row.mark) || row.detail=="Staged" ? 0x18ab91 : 0x609aff)
                if i%2==0 {c._fill(box(254,y,main,54),fog,radius:9)}
                c._fill(box(268,y+22,10,10),tone,radius:5)
                label(row.label,291,y+18,14,ink,main-212,true)
                label(row.detail,291,y+38,12,muted,main-212)
                hits.append((box(254,y,main,54),{self.inspect(row)}))
                if page == .changes {
                    let staged=row.mark.first != " " && row.mark != "??"
                    button(staged ? "Unstage":"Stage",w-130,y+11,94){
                        self.modify(staged ? ["restore","--staged","--",row.key]:["add","--",row.key],staged ? "Unstaged":"Staged")
                    }
                } else if page == .cloud {
                    label(row.mark,w-195,y+27,10,muted,70,true)
                    button("Manage  ›",w-123,y+11,86){self.manage(row)}
                } else {
                    label(row.mark,w-148,y+27,12,blue,111,true)
                }
            }
        }
        if hasInput {
            button(page == .assistant ? "Send…" : "Commit…",w-174,h-81,146,true){self.submit()}
        }
        let status=warning.isEmpty ? (notice.isEmpty ? "Local Git    /    GitHub CLI    ·    Review changes before publishing" : notice):warning
        label(status,254,h-23,12,warning.isEmpty ? muted:NSColor(0xda5259),main,true)
    }
}

private let guide="""
1   Decide where your question can go.

On this computer, start LM Studio, load a chat model, then start the server in Developer on port 1234. Or start Ollama and download a supported model through Settings → Nautica AI in Native.

Online, install Claude Code or Codex CLI. Open Terminal, run claude or codex, then follow the sign-in instructions. Your account’s usage limits apply.

For another service, see /usr/share/doc/pacific-native/AI.md on the host. This integration requires the Nautica OS Native AI bridge.

2   Click Back and Refresh. Select a provider to send a test message. Choose Use This AI to connect it for this session.

3   Type a question below the provider list. Review the message and destination, then click Send. No repository content is attached automatically. Responses are suggestions, never commands.
"""
