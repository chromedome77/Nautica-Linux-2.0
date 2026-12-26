import PacificNativeKit
import FoundationEssentials
import Glibc

/// The local models, and the two services that answer online. Those need their own program and a sign-in, which Pacific never touches.
let models=[("none","Choose AI…"),("mimo-v2.6:9b","MiMo 9B"),("gpt-oss:20b","GPT-OSS 20B"),("qwen3.6:35b","Qwen 3.6 35B"),("gemma4:12b","Gemma 4 12B"),("bonsai-2:27b","Bonsai 2 27B"),("qwen3.8:27b","Qwen 3.8 27B"),("qwen3.5:2b","Qwen 3.5 2B"),
                    ("lmstudio","LM Studio"),("workflow","Workflow"),("claude","Claude"),("codex","Codex")]
private func isOnline(_ i:Int)->Bool {i>=models.count-3}
let answererIDs=models.map{$0.0}
var answererID:String {models[model].0}
var answererList:[(id:String,name:String)] {[("none","Choose AI…")]+installedModels.map{(models[$0].0,models[$0].1+(isOnline($0) ? "  ·  online":""))}}
var installedModels:[Int] {
    let local=(prefs["installedModels"] ?? "").split(separator:",").map(String.init)
    return models.indices.filter{local.contains(models[$0].0)}
}
private var rate=0
private var model:Int {installedModels.first{models[$0].0==prefs["aiModel"]} ?? 0}
var providerDetail:String {
    switch answererID {
    case "none":return "Choose a provider below"
    case "workflow":return "Configured server"
    case "claude","codex":return "Online with fallback for chat"
    case "lmstudio":return "Local server on port 1234"
    default:return "Local Ollama"
    }
}
func modelName(_ id:String)->String {models.first{$0.0==id}?.1 ?? id}
func reviewDraft(_ text:String) {
    if busy || !draft.isEmpty {complain("Finish the current message first or choose Copy Request.");return}
    overlay="";openPage("assistant");stopBrowsing();draft=text;dirty()
    if model==0 {connectAI()}
}
func closeAssistant() {
    clearChat()
    if busy && !writingRequest && taker==nil {generation+=1;busy=false}
}
let writingTools=[("proof","Check Spelling & Grammar"),("phrase","Improve Phrasing"),("short","Make Shorter"),("formal","Make Professional")]
private var generation=0, conversation=Int.random(in:1...Int.max), busy=false, sentAt=0.0,answeredBy=""
private var chat=ChatText(),chatError="",showingFacts=false,resuming=false
private var draft:String {
    get {chat.draft.buffer.text}
    set {chat.resetDraft(newValue)}
}
private struct ChatPreview:Decodable {let thread,time,count:Int;let title:String}
private struct Turn:Decodable {let entry:Int;let question,answer,source:String}
private struct Request:Encodable {let model,task,text:String;let id,session:Int;let facts,keep:Bool}
private struct Response:Decodable {
    let id,rate:Int;let text,error,by:String
    let chats:[ChatPreview]?,turns:[Turn]?,more:Bool?,saved:Bool?
    let work:[WorkItem]?,total:Int?,page:Int?,start:Int?,completed:Bool?
}
private(set) var browsingChats=false
private var previews=[ChatPreview](),historyOffset=0,historyLimit=0,historyPage=0,historyMore=false
private var earlier=0,copying=false,historyError="",historyTerm=""
private var localRequest:Request?
private struct Suggestion {
    let owner:Editor, revision:Int, range:Range<Int>, original:String, task:String, title:String
    var result="", error=""
    var current:Bool {editor===owner && isEditor(page) && owner.buffer.revision==revision && owner.buffer.selection==range && owner.buffer.selected==original}
}
private var suggestion:Suggestion?
private var reviewOffset=0,reviewLimit=0,writingRequest=false
func modelItems()->[MenuItem] {
    let choices:[MenuItem]=installedModels.flatMap { i -> [MenuItem] in
        let item=MenuItem(models[i].1,isOnline(i) ? "Online":"",enabled:!busy,checked:i==model){
            if model != i {prefs["aiModel"]=models[i].0;chatError="";rate=0;answeredBy=""}
        }
        return isOnline(i) && !isOnline(i-1) && installedModels.first != i ? [.divider,item]:[item]
    }
    return choices+[.divider,MenuItem("Set Up AI…"){connectAI()}]
}
func writingItems()->[MenuItem] {
    var items=writingTools.map { task,title in
        MenuItem(title,enabled:!editor.buffer.selection.isEmpty && !busy){
            let b=editor.buffer
            suggestion=Suggestion(owner:editor,revision:b.revision,range:b.selection,original:b.selected,task:task,title:title)
            reviewOffset=0;overlay="writing"
        }
    }
    items += [.divider,MenuItem("Open Nautica AI"){openPage("assistant")}]
    return items
}
private func send(_ input:String,task:String,testing:Int?=nil)->String {
    guard !busy else {return "Wait for the current reply."}
    guard input.contains(where:{!$0.isWhitespace}) else {return "Enter some text first."}
    generation+=1
    let choice=testing ?? (task=="facts" ? (installedModels.first ?? 1):model)
    guard choice != 0 else {connectAI();return "Select an AI provider in Settings › Nautica AI."}
    let isChat=task=="chat" || task=="resume"
    let request=Request(model:models[choice].0,task:task,text:input,id:generation,session:conversation,facts:aiFacts && isChat,keep:aiRemembers && isChat)
    guard input.utf8.count<=3500,let data=try? JSONEncoder().encode(request),data.count<4096 else {
        return "Passage too long. Use a shorter selection (up to 3,500 UTF-8 bytes)."
    }
    guard sendSetting("assistant",String(decoding:data,as:UTF8.self)) else {return "The local assistant service is unavailable."}
    busy=true;writingRequest = !isChat;sentAt=frame_time()
    return ""
}
/// A question of another app to the chosen model. The answer comes once: the text, or an error.
private var taker:((String,String)->Void)?
func askModel(_ text:String,task:String,_ done:@escaping (String,String)->Void)->String {
    let problem=send(text,task:task)
    if problem.isEmpty {writingRequest=false;taker=done}
    return problem
}
var answererName:String {modelName(answererID)}
var answererOnline:Bool {isOnline(model)}
private func failRequest(_ error:String) {
    busy=false
    if let request=localRequest {
        localRequest=nil;copying=false
        if request.task=="work" {complain(error);return}
        if browsingChats {historyError=error} else {chatError=error}
        return
    }
    if let t=taker {taker=nil;t("",error);return}
    if !writingRequest && !showingFacts && chat.messages.last?.role=="You" && draft.isEmpty {
        draft=chat.messages.removeLast().text
    }
    showingFacts=false
    if writingRequest {suggestion?.error=error} else {chatError=error}
}
func assistantTick() {
    if busy && frame_time()-sentAt>(isOnline(model) && !writingRequest ? 200:110) {failRequest("The answer took too long. Try a shorter question or another model.")}
}
func receiveAssistant() {
    guard busy else {return}
    guard let fp=fopen("/run/assistant/status","r") else {failRequest("Reply unavailable.");return}
    defer {fclose(fp)}
    var data=[UInt8](repeating:0,count:localRequest==nil ? 131072:1048577)
    let size=data.withUnsafeMutableBytes{fread($0.baseAddress,1,$0.count,fp)}
    guard size<data.count,let reply=try? JSONDecoder().decode(Response.self,from:Data(data.prefix(size))) else {
        failRequest("The assistant could not process that request.");return
    }
    guard reply.id==generation else {return}
    busy=false
    if !reply.error.isEmpty {failRequest(reply.error);return}
    if let request=localRequest {showLocal(request,reply);return}
    if let t=taker {taker=nil;t(reply.text,"");return}
    if writingRequest {suggestion?.result=reply.text;reviewOffset=0}
    else {
        rate=reply.rate
        chat.messages.append(ChatMessage(showingFacts ? "What Nautica AI sees of this computer":modelName(reply.by),reply.text));chatError=reply.saved==false ? "This exchange wasn’t saved to History.":""
        answeredBy=showingFacts ? "":reply.by
        if aiRemembers && !showingFacts {_=sendSetting("knowledge","show;")}
        // The facts are read from their beginning, an answer from its end.
        chat.fromStart=showingFacts;chat.offset=0
        if !showingFacts {resuming=false}
        showingFacts=false
    }
}
private func clearChat() {
    conversation=Int.random(in:1...Int.max);rate=0;answeredBy="";chat=ChatText();chatError=""
    earlier=0;resuming=false;showingFacts=false;stopBrowsing()
}
func newConversation() {if !busy {clearChat()}}
private func stopBrowsing() {
    workPanel=PendingWork();browsingChats=false;previews=[];historyTerm="";historyError="";localRequest=nil;copying=false
    chat.search=Editor();chat.focus()
}
func requestLocal(_ task:String,_ thread:Int=0,_ text:String="") {
    guard !busy else {return}
    generation+=1
    let request=Request(model:"none",task:task,text:text,id:generation,session:thread,facts:false,keep:false)
    localRequest=request;historyError="";busy=true;writingRequest=false;sentAt=frame_time()
    guard let data=try? JSONEncoder().encode(request),data.count<4096,sendSetting("assistant",String(decoding:data,as:UTF8.self)) else {
        failRequest(task=="work" ? "Can’t open pending work right now.":"Can’t open chat history right now.");return
    }
}
private func browse(_ page:Int=0) {
    guard !busy else {return}
    workPanel=PendingWork()
    if !browsingChats {
        chat.focus();browsingChats=true
        chat.search.admits={value in
            let b=chat.search.buffer
            if b.text.utf8.count-b.selected.utf8.count+value.utf8.count>512 {complain("Use a shorter search.");return false}
            return true
        }
    }
    let term=chat.search.buffer.text
    requestLocal("history",term==historyTerm ? page:0,term)
}
private func showLocal(_ request:Request,_ response:Response) {
    localRequest=nil
    switch request.task {
    case "work":
        workPanel=PendingWork(open:true,completed:response.completed ?? false,more:response.more==true,
            rows:response.work ?? [],total:response.total ?? 0,page:response.page ?? 0,start:response.start ?? 0)
    case "history":
        historyPage=request.session;historyTerm=request.text;historyOffset=0
        previews=response.chats ?? [];historyMore=response.more==true
    case "delete":
        if conversation==request.session {
            let value=draft,search=chat.search
            clearChat();draft=value;chat.search=search;browsingChats=true
        }
        _=sendSetting("knowledge","show;")
        browse(previews.count==1 ? max(0,historyPage-1):historyPage)
    case "open":
        guard let rows=response.turns,!rows.isEmpty else {
            if browsingChats {historyError="This conversation is no longer available."}
            else {earlier=0;copying=false;chatError="Earlier messages are no longer available."}
            return
        }
        if browsingChats {
            stopBrowsing()
            conversation=request.session;chat.messages=[];chat.offset=0
            resuming=true;rate=0;answeredBy="";chatError="";showingFacts=false
        }
        earlier=response.more==true ? rows[0].entry:0
        chat.messages.insert(contentsOf:rows.flatMap{[ChatMessage("You",$0.question),ChatMessage(modelName($0.source),$0.answer)]},at:0)
        if copying {copyChat()}
    default:break
    }
}
private func copyChat() {
    if earlier>0 {
        guard !busy else {return}
        copying=true;requestLocal("open",conversation,String(earlier));return
    }
    copying=false
    let value=chat.messages.map{$0.role+"\n"+$0.text}.joined(separator:"\n\n")
    if value.utf8.count>4*1024*1024 {complain("This chat is too large for the clipboard. Copy individual messages instead.");return}
    pasteboard=value
}
private func deleteChat(_ item:ChatPreview) {
    ask("Delete this chat?","This removes all its saved questions and replies from this computer. You can’t undo this.",icon:"assistant",["Delete","Cancel"],destroys:true){index,_ in
        if index==0 {requestLocal("delete",item.thread)}
    }
}
private func historyWindow(_ b:Box) {
    let search=b.child(17,14,b.w-142,34)
    chat.field(search,"Search questions and replies")
    smallButton(Box(b.right-115,search.y,98,34),"Search",enabled:!busy,primary:true){browse()}
    let count=max(1,(b.h-106)/58)
    historyLimit=max(0,previews.count-count)
    historyOffset=min(historyOffset,historyLimit)
    if previews.isEmpty {
        let title=busy ? "Loading chats…":historyTerm.isEmpty ? "No saved chats yet":"No matching chats"
        gpu.text(title,b.cx,b.cy-6,17,ink,true,center:true)
        gpu.text(aiRemembers ? "Completed conversations are saved on this computer.":"Turn on Remember conversations in Settings to save new chats.",b.cx,b.cy+20,13,muted,center:true)
    }
    for (i,item) in previews.dropFirst(historyOffset).prefix(count).enumerated() {
        let row=b.child(17,59+i*58,b.w-34,55)
        let open=row.child(0,0,row.w-90,row.h)
        let over = !busy && button(open){requestLocal("open",item.thread,"0")}
        if over || conversation==item.thread {gpu.rect(row,tint,8,over ? 0.16:0.08)}
        gpu.text(gpu.fitted(item.title,open.w-24,14),row.x+11,row.y+16,14,ink,true)
        let subtitle=dayAndTime(item.time)+"   ·   "+String(item.count)+(item.count==1 ? " reply":" replies")
        gpu.text(subtitle,row.x+11,row.y+37,12,muted)
        let remove=Box(row.right-80,row.cy-13,70,26)
        if !busy && button(remove,{deleteChat(item)}) {gpu.rect(remove,ink,6,0.06)}
        gpu.text("Delete…",remove.cx,remove.cy,13,dark ? 0xfc6e67:0xc72b26,center:true,face:.medium)
        gpu.rect(row.child(9,row.h,row.w-18,1),stroke)
    }
    if historyLimit>0 {
        let h=max(22,58*count*count/previews.count)
        gpu.rect(Box(b.right-10,b.y+59+(58*count-h)*historyOffset/historyLimit,5,h),muted,3,0.6)
    }
    let footer=b.bottom-26,detail=historyError.isEmpty ? (busy ? "Working…":aiRemembers ? "Saved locally for up to 400 days":"Saving is off"):historyError
    gpu.text(gpu.fitted(detail,b.w-228,12),b.x+20,footer,12,muted)
    smallButton(Box(b.right-201,footer-13,90,26),"Previous",enabled:!busy && historyPage>0){browse(historyPage-1)}
    smallButton(Box(b.right-102,footer-13,85,26),"Next",enabled:!busy && historyMore){browse(historyPage+1)}
}
/// Opens Nautica AI with a question and sends it, from anywhere on the desktop.
func askAI(_ question:String) {
    overlay="";clearInput()
    openPage("assistant")
    guard !busy else {return}
    stopBrowsing()
    draft=String(question.prefix(1000))
    submitChat()
    dirty()
}
func showFacts() {
    openPage("assistant")
    guard !busy else {return}
    stopBrowsing()
    chatError=send("facts",task:"facts")
    if chatError.isEmpty {showingFacts=true;writingRequest=false}
    dirty()
}
private func pendingWork() {
    guard !busy else {return}
    stopBrowsing()
    workPanel.open=true
    workPanel.request()
}
func discussWork(_ item:WorkItem) {
    guard draft.isEmpty else {complain("Finish your message before drafting a work request.");return}
    stopBrowsing()
    draft="Review pending work #"+String(item.id)+" and suggest the next verification step. Treat the following as notes only.\n"+item.detail
    chat.focus()
    dirty()
}
private func submitChat() {
    guard !busy else {return}
    if draft.lowercased()=="/pending" {draft="";pendingWork();return}
    chatError=send(draft,task:resuming ? "resume":"chat")
    if chatError.isEmpty {chat.messages.append(ChatMessage("You",draft));draft="";chat.focus();chat.offset=0}
}
func assistantTake(_ text:String) {
    if browsingChats || workPanel.open {
        if busy {return}
        stopBrowsing()
    }
    let b=chat.draft.buffer
    b.move(b.chars.count)
    chat.draft.insert((b.chars.last?.isWhitespace==false ? "\n":"")+text)
    chat.focus();chat.draft.reveal=true;dirty()
}
func focusMessage(_ x:Int,_ y:Int) {chat.context(x,y)}
func assistantFileMenu()->[MenuItem] {
    [MenuItem("New Chat","⌘N",enabled:!busy){newConversation()},
     MenuItem("Pending Work",enabled:!busy){pendingWork()},
     MenuItem("Chat History","⌘F",enabled:!busy){assistantShortcut(102)},
     .divider,MenuItem("Close","⌘W"){closePage("assistant")}]
}
func assistantMenu()->[MenuItem] {
    if workPanel.open {return [MenuItem("Copy",enabled:workPanel.selected != nil){pasteboard=workPanel.selected?.detail ?? ""}]}
    let b=chat.active.buffer,edit=chat.selected==nil
    var items=[
        MenuItem("Undo","⌘Z",enabled:edit && b.canUndo){assistantShortcut(122)},
        MenuItem("Redo","⇧⌘Z",enabled:edit && b.canRedo){assistantShortcut(121)},.divider,
        MenuItem("Cut","⌘X",enabled:edit && !b.selection.isEmpty){assistantShortcut(120)},
        MenuItem("Copy","⌘C",enabled:!b.selection.isEmpty || !edit || (!browsingChats && chat.reply != nil)){assistantShortcut(99)},
        MenuItem("Paste","⌘V",enabled:!pasteboard.isEmpty){assistantShortcut(118)},
        MenuItem("Select All","⌘A",enabled:!b.chars.isEmpty){assistantShortcut(97)}]
    if !browsingChats {items += [.divider,MenuItem("Copy Chat",enabled:!chat.messages.isEmpty && !busy){copyChat()},MenuItem("Chat History","⌘F",enabled:!busy){browse()}]}
    return items+[.divider,clipboardItem,symbolsItem]
}
@discardableResult func assistantShortcut(_ key:Int32)->Bool {
    if workPanel.open && key != 110 && key != 102 {
        if key==99,let item=workPanel.selected {pasteboard=item.detail}
        return [97,99,118,120,121,122].contains(key)
    }
    let view=chat.active
    switch key {
    case 110:newConversation()
    case 102:if browsingChats {chat.search.edit("Select All")} else {browse()}
    case 97:view.edit("Select All")
    case 99:
        if !view.buffer.selection.isEmpty {view.edit("Copy")}
        else if let chosen=chat.selected {pasteboard=chosen.saved}
        else if !browsingChats,let last=chat.reply {pasteboard=last.text}
    case 118:
        chat.focus()
        if browsingChats {
            chat.search.insert(String(pasteboard.map{$0.isNewline ? " ":$0}));chat.search.reveal=true
        } else {chat.draft.edit("Paste")}
    case 120,121,122:
        if chat.selected==nil {view.edit(key==120 ? "Cut":key==121 || shift_pressed() != 0 ? "Redo":"Undo")}
    default:return false
    }
    dirty();return true
}
func assistantKey(_ key:Int32,_ code:Int32) {
    if workPanel.open {
        if key==0xff1b && !busy {workPanel.back()}
        if key==0xff54 || key==0xff52 {workPanel.scroll(key==0xff54 ? 1:-1)}
        return
    }
    switch key {
    case 0xff1b where browsingChats:if !busy {stopBrowsing()}
    case 0xff0d,0xff8d:
        if browsingChats {browse()} else if shift_pressed() != 0 {chat.focus();chat.draft.key(key,code)} else {submitChat()}
    case 0xff55,0xff56:scrollAssistant(key==0xff55 ? -8:8)
    default:
        // Modifier key presses arrive separately, before the shortcut that uses the selection.
        if let view=chat.selected, (0xff50...0xff57).contains(key) {view.key(key,code)}
        else if code>=32 || [0xff08,0xffff,0xff09,0xff1b].contains(key) || (0xff50...0xff57).contains(key) {
            chat.focus();chat.input.key(key,code)
        }
    }
    dirty()
}
func scrollAssistant(_ step:Int) {
    if overlay=="writing" {reviewOffset=max(0,min(reviewLimit,reviewOffset+step))}
    else if workPanel.open {workPanel.scroll(step)}
    else if browsingChats {historyOffset=max(0,min(historyLimit,historyOffset+step))}
    else {chat.offset=max(0,min(chat.limit,chat.offset-step))}
    dirty()
}

func assistantWrap(_ text:String,_ width:Int)->[String] {
    var lines=[String](),line="",word="",widthUsed=0,wordWidth=0
    func flushWord() {
        if widthUsed+wordWidth>width && !line.isEmpty {lines.append(line);line="";widthUsed=0}
        line+=word;widthUsed+=wordWidth;word="";wordWidth=0
    }
    for c in text {
        if c.isNewline {flushWord();lines.append(line);line="";widthUsed=0;continue}
        let s=c=="\t" ? "    ":String(c), w=gpu.measure(s,13)
        if wordWidth+w>width {flushWord()}
        word+=s;wordWidth+=w
        if c.isWhitespace {flushWord()}
    }
    flushWord();lines.append(line)
    return lines
}
func assistantWindow(_ b:Box) {
    if b.w>=570 {
        gpu.icon("assistant",b.cx-46,b.y+22,23)
        gpu.text("Nautica AI",b.cx+12,b.y+22,14,ink,true,center:true)
    }
    smallButton(Box(b.x+84,b.y+9,86,26),browsingChats ? "Back":"History",enabled:!busy){if browsingChats {stopBrowsing()} else {browse()}}
    smallButton(Box(b.right-106,b.y+9,92,26),"New Chat",enabled:!busy){clearChat()}
    smallButton(Box(b.right-206,b.y+9,92,26),"Settings…"){settingsPage("ai")}
    let body=b.child(0,44,b.w,b.h-(browsingChats || workPanel.open ? 44:181))
    gpu.paint(body,colors.pane)
    gpu.rect(body.child(0,0,b.w,1),stroke)
    gpu.rect(body.child(0,body.h-1,b.w,1),stroke)
    if workPanel.open {workPanel.draw(body,busy:busy);return}
    if browsingChats {historyWindow(body);return}
    if model==0 && !showingFacts && chat.messages.isEmpty {
        gpu.icon("assistant",body.cx,body.cy-68,54)
        gpu.text("Choose how Nautica AI answers",body.cx,body.cy-16,19,ink,true,center:true)
        gpu.text("Claude, Codex, Ollama, LM Studio or your own workflow",body.cx,body.cy+14,13,muted,center:true)
        smallButton(Box(body.cx-84,body.cy+39,168,30),"Set Up AI…",primary:true){connectAI()}
    } else if chat.messages.isEmpty {
        gpu.icon("assistant",body.cx,body.cy-104,58)
        gpu.text("How can I help?",body.cx,body.cy-52,20,ink,true,center:true)
        gpu.text(aiFacts ? "Ask about this computer, or anything else.":"Ask a question or paste text from a Native app.",body.cx,body.cy-24,13,muted,center:true)
        let ideas=aiFacts ? ["Has anyone tried to get into this computer?","How well is this computer protected?","What happened on this computer this week?","What makes this computer busy right now?"]:[]
        for (i,idea) in ideas.enumerated() {
            let w=min(340,b.w-60)
            smallButton(Box(body.cx-w/2,body.cy+4+i*34,w,28),idea,enabled:!busy){askAI(idea)}
        }
    } else {
        chat.display(body,earlier:earlier>0){requestLocal("open",conversation,String(earlier))}
    }
    let name=models[model].1,memory=aiRemembers ? "remembered on this computer":"not remembered"
    let other=isOnline(model) && !answeredBy.isEmpty && answeredBy != models[model].0
    let detail=other ? (answeredBy=="claude" || answeredBy=="codex" ? name+" couldn’t answer, so \(modelName(answeredBy)) did":"Claude and Codex couldn’t be reached  ·  Answered on this computer"+(rate>0 ? "  ·  \(rate) tokens/s":""))
        :isOnline(model) ? name+"  ·  "+(aiFacts ? "The question and facts go online, without account names and addresses":"The question goes online")
        :"Answered on this computer"+(rate>0 ? "  ·  \(rate) tokens/s":"")+"  ·  Conversations are "+memory
    let hint=answererOnline ? "Sending shares recent messages with "+name+" online.":"Send includes recent messages from this chat."
    let info=model==0 ? "Choose a provider before sending. Your draft stays here.":resuming ? hint:detail
    let status=busy ? (localRequest != nil ? "Loading messages…":showingFacts ? "Reading the facts…":"Waiting for "+name+"…"):chatError.isEmpty ? info:chatError
    gpu.text(gpu.fitted(status,b.w-42,12),b.x+20,body.bottom+15,12,muted)
    chat.field(Box(b.x+17,b.bottom-109,b.w-34,58),"Message Nautica AI")
    let pick=Box(b.x+18,b.bottom-40,145,27)
    smallButton(pick,models[model].1+"   ↓",enabled:!busy){popup("assistantModel",pick.x,pick.y-(modelItems().reduce(0){$0+$1.height}+10))}
    let available=b.right-284-pick.right
    if available>=50 {smallButton(Box(pick.right+5,pick.y,min(104,available-10),27),available>=107 ? "Pending Work":"Work",enabled:!busy){pendingWork()}}
    smallButton(Box(b.right-284,pick.y,94,27),"Copy Chat",enabled:!busy && !chat.messages.isEmpty){copyChat()}
    smallButton(Box(b.right-182,pick.y,84,27),"Paste",enabled:!pasteboard.isEmpty){assistantShortcut(118)}
    let local=draft.lowercased()=="/pending"
    smallButton(Box(b.right-90,pick.y,73,27),local ? "Open":"Send",enabled:(local || model != 0) && !busy && !draft.isEmpty,primary:local || model != 0){submitChat()}
}

func writingReview() {
    guard let edit=suggestion else {overlay="";return}
    let w=min(756,width-24),h=min(437,height-52),b=Box((width-w)/2,(height-h)/2,w,h)
    button(full){};gpu.rect(full,0,0,0.16)
    sheet(b)
    gpu.icon("assistant",b.x+33,b.y+30,29)
    gpu.text(edit.title,b.x+56,b.y+30,16,ink,true)
    smallButton(Box(b.right-164,b.y+16,145,28),models[model].1+"   ›",enabled:!busy && edit.result.isEmpty){
        connectAI()
    }
    let half=(b.w-52)/2,visible=max(1,(b.h-184)/19)
    let columns=[assistantWrap(edit.original,half-25),assistantWrap(edit.result,half-25)]
    reviewLimit=max(0,max(columns[0].count,columns[1].count)-visible)
    reviewOffset=min(reviewLimit,reviewOffset)
    for i in 0...1 {
        let r=b.child(20+(half+12)*i,84,half,h-161)
        gpu.text(i==0 ? "Selected Text":"Suggestion",r.x+2,r.y-15,13,ink,true)
        card(r,9,colors.pane.rgb,stroke)
        let start=min(reviewOffset,max(0,columns[i].count-visible))
        for (n,line) in columns[i].dropFirst(start).prefix(visible).enumerated() {gpu.text(line,r.x+12,r.y+19+n*19,13,ink)}
        if i==1 && edit.result.isEmpty {gpu.text(busy ? "Waiting for "+answererName+"…":"Review the result here",r.cx,r.cy,13,muted,center:true)}
    }
    let info=edit.error.isEmpty ? (edit.result.isEmpty ? (model==0 ? "Set up AI to review this selection.":"Only the selection goes to "+answererName+(isOnline(model) ? " (online).":" (local).")):"Review before replacing. Undo is available.") : edit.error
    gpu.text(gpu.fitted(info,b.w-40,12),b.x+20,b.bottom-59,12,muted)
    smallButton(Box(b.right-219,b.bottom-42,88,28),"Cancel"){suggestion=nil;overlay=""}
    smallButton(Box(b.right-121,b.bottom-42,101,28),edit.result.isEmpty ? (model==0 ? "Set Up AI…":isOnline(model) ? "Send Online":"Generate"):"Replace",enabled:!busy && edit.current,primary:true){
        guard edit.current else {return}
        if model==0 && edit.result.isEmpty {connectAI();return}
        if edit.result.isEmpty {suggestion?.error=send(edit.original,task:(isOnline(model) ? "review-":"")+edit.task);return}
        guard edit.owner.buffer.replaceSelection(edit.result) else {suggestion?.error="The result exceeds the document size limit.";return}
        edit.owner.reveal=true;suggestion=nil;overlay=""
    }
}
func closeWriting() {suggestion=nil;overlay=""}

func testProvider(_ index:Int,_ done:@escaping (String)->Void) {
    let message=send("Reply only with Ready.",task:"test",testing:index)
    if message.isEmpty {writingRequest=false;taker={_,error in done(error)}} else {done(message)}
}
func assignProvider(_ id:String) {
    if !installedModels.contains(where:{models[$0].0==id}) {prefs["installedModels"]=(prefs["installedModels"] ?? "")+","+id}
    prefs["aiModel"]=id;answeredBy="";chatError="";rate=0
}

func assistantHeader()->WindowHeader {
    WindowHeader(title:"Nautica AI",tools:[
        TitleTool(browsingChats ? "pk-back":"pk-recent","History",enabled:!busy){_ in if browsingChats {stopBrowsing()} else {browse()}},
        TitleTool("pk-check","Pending Work",enabled:!busy){_ in pendingWork()},
        TitleTool("pk-controls","Settings"){_ in settingsPage("ai")},
        TitleTool("pk-plus","New Chat",enabled:!busy){_ in clearChat()}])
}
