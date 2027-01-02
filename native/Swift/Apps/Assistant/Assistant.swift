import PacificNativeKit
import FoundationEssentials
import Glibc

/// The local models, and the two services that answer online. Those need their own program and a sign-in, which Pacific never touches.
let models=[("none","Choose AI…"),("mimo-v2.6:9b","MiMo 9B"),("gpt-oss:20b","GPT-OSS 20B"),("qwen3.6:35b","Qwen 3.6 35B"),("gemma4:12b","Gemma 4 12B"),("gemma4:26b-a4b-it-qat","Gemma 4 26B QAT"),("bonsai-2:27b","Bonsai 2 27B"),("qwen3.8:27b","Qwen 3.8 27B"),("qwen3.5:2b","Qwen 3.5 2B"),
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
    dropNode("assistant")
    if busy && !writingRequest && taker==nil {stopAnswer()}
    clearChat()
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
private struct AIOptions:Encodable {
    let mode,charts,ref:String
    let report,research,investigate:Bool
    let local,vision:Bool
    let network:String?
    enum CodingKeys:String,CodingKey {case mode,charts,ref,report,research,investigate,vision,network,local="private"}
}
private var makeReport=false,research=false,forceChart=false,partial=false
var chatWorking:Bool {busy}
func prepareChat(){if !busy {research=false;chatError="";stopBrowsing()}}
private struct Request:Encodable {let model,task,text:String;let id,session:Int;let facts,keep:Bool;var uiRefs:[String]?;var options:AIOptions?;var instruction,style,language:String?;var explain,whole:Bool?;var window:Int?;var live:[LiveValue]?}
private struct Response:Decodable {
    let id,rate:Int;let text,error,by:String
    let destination:ReportDestination?
    let progress:TestProgress?
    let patch:String?
    let ref,title,illustration,explanation,table:String?,partial,chart:Bool?
    let points:[InsightPoint]?
    let chats:[ChatPreview]?,turns:[Turn]?,more:Bool?,saved:Bool?
    let request:ChangeRequest?
    let review:String?
    let work:[WorkItem]?,total:Int?,page:Int?,start:Int?,completed:Bool?
}
private(set) var browsingChats=false
private var previews=[ChatPreview](),historyOffset=0,historyLimit=0,historyPage=0,historyMore=false
private var earlier=0,copying=false,historyError="",historyTerm=""
private var localRequest:Request?
private var writingRequest=false
func modelItems()->[MenuItem] {
    let choices:[MenuItem]=installedModels.flatMap { i -> [MenuItem] in
        let item=MenuItem(models[i].1,isOnline(i) ? "Online":"",enabled:!busy,checked:i==model){
            if model != i {prefs["aiModel"]=models[i].0;chatError="";rate=0;answeredBy=""}
        }
        return isOnline(i) && !isOnline(i-1) && installedModels.first != i ? [.divider,item]:[item]
    }
    return choices+[.divider,MenuItem("Set Up AI…"){connectAI()}]
}
func sendWriting(_ text:String,task:String,instruction:String?,language:String?=nil,whole:Bool?=nil,refresh:Bool=false)->String {
    send(text,task:(answererOnline ? "review-":"")+task,instruction:instruction,language:language,whole:whole)
}
func closeWriting() {
    if busy && writingRequest {stopAnswer()}
    suggestion=nil;overlay="";dirty()
}
private func send(_ input:String,task:String,testing:Int?=nil,uiRefs:[String]?=nil,instruction:String?=nil,style:FigureStyle?=nil,explain:Bool?=nil,language:String?=nil,whole:Bool?=nil,refresh:Bool=false)->String {
    guard !busy else {return "Wait for the current reply."}
    guard (instruction ?? input).contains(where:{!$0.isWhitespace}) else {return "Enter some text first."}
    generation+=1
    let choice=testing ?? (task=="facts" ? (installedModels.first ?? 1):model)
    guard choice != 0 else {connectAI();return "Select an AI provider in Settings › Nautica AI."}
    let isChat=task=="chat" || task=="resume"
    if on("aiPrivate") && isOnline(choice) && task != "facts" {return "Private mode requires a local model."}
    var request=Request(model:models[choice].0,task:task,text:input,id:generation,session:conversation,facts:aiFacts && isChat,keep:task != "appTest" && task != "image" && aiRemembers && !on("aiPrivate") && (isChat || testing==nil))
    request.uiRefs=uiRefs
    request.window=appTest?.id
    request.language=language;request.whole=whole
    request.instruction=instruction;request.style=style?.rawValue;request.explain=explain
    if isChat {
        let charts=forceChart ? "always":prefs["aiCharts"] ?? "auto"
        let check=answererID=="codex" && !on("aiPrivate") && !research && approvedEvidence==nil && aiFacts
        let network:String?=check ? (refresh ? "refresh":on("aiNetworkResearch") ? "auto":nil):nil
        request.options=AIOptions(mode:prefs["aiMode"] ?? "auto",charts:charts,ref:approvedEvidence?.ref ?? "",report:makeReport,research:research,investigate:on("aiInvestigate"),local:on("aiPrivate"),vision:answererID=="codex" && (approvedEvidence?.images ?? 0)>0,network:network)
    }
    if task=="chat" {
        request.live=liveValues()
        // A very long message leaves no room in the packet. Changes are asked for in a few words.
        if (try? JSONEncoder().encode(request)).map({$0.count>=4096}) ?? true {request.live=nil}
    }
    guard input.utf8.count+(instruction?.utf8.count ?? 0)<=3500,let data=try? JSONEncoder().encode(request),data.count<4096 else {
        return "Passage too long. Use a shorter selection (up to 3,500 UTF-8 bytes)."
    }
    guard sendSetting("assistant",String(decoding:data,as:UTF8.self)) else {return "The local assistant service is unavailable."}
    busy=true;writingRequest = !isChat && task != "image" && task != "appTest";sentAt=frame_time()
    return ""
}
/// A question of another part of the desktop to the chosen model. The answer comes once: the text, or an error.
private var taker:((String,String)->Void)?
func askModel(_ text:String,task:String,_ done:@escaping (String,String)->Void)->String {
    let problem=send(text,task:task)
    if problem.isEmpty {writingRequest=false;taker=done}
    return problem
}
func discussUI(_ prompt:String,images:[String],done:@escaping (String,String)->Void)->String {
    guard let provider=models.firstIndex(where:{$0.0=="codex"}) else {return "Codex is unavailable."}
    let problem=send(prompt,task:"uiFix",testing:provider,uiRefs:images)
    if problem.isEmpty {writingRequest=false;taker=done}
    return problem
}
func stopUIDiscussion() {if busy && taker != nil {stopAnswer()}}
var answererName:String {modelName(answererID)}
var answererOnline:Bool {isOnline(model)}
private func failRequest(_ error:String) {
    finishAppTest()
    if partial {chat.messages.removeLast();partial=false}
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
    if !writingRequest && !showingFacts {chatAnswered(nil)}
    showingFacts=false
    if writingRequest {suggestion?.error=error} else {chatError=error}
}
func assistantTick() {
    chatTick()
    appTest?.tick()
    if busy && frame_time()-sentAt>(isOnline(model) && !writingRequest ? 210:125) {failRequest("The answer took too long. Try a shorter question or another model.")}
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
    if let update=reply.progress {appTest?.receive(update);return}
    finishAppTest()
    if partial {chat.messages.removeLast();partial=false}
    if reply.partial==true {
        chat.messages.append(ChatMessage(modelName(reply.by),reply.text))
        partial=true;return
    }
    busy=false
    if !reply.error.isEmpty {failRequest(reply.error);return}
    if let request=localRequest {showLocal(request,reply);return}
    if let t=taker {taker=nil;t(reply.text,"");return}
    if writingRequest {suggestion?.receive(reply.text,patch:reply.patch)}
    else {
        rate=reply.rate
        let figure=AnswerFigure(reply.illustration,reply.title,reply.explanation,reply.table)
        chat.messages.append(ChatMessage(showingFacts ? "What Nautica AI sees of this computer":modelName(reply.by),reply.text,points:reply.points,figure:figure,facts:showingFacts));chatError=reply.saved==false ? "This exchange wasn’t saved to History.":""
        if !showingFacts {chat.messages.last?.change=reply.request.map(ChangeCard.init)}
        if page=="assistant" && overlay.isEmpty && !asking && pending==nil {figure?.open()}
        if !showingFacts,let ref=reply.ref {
            chat.messages.last?.ref=ref
            chat.messages.last?.review=reply.review
            if let destination=reply.destination,let message=chat.messages.last {
                message.destination=destination
                saveChatReport(message)
            } else if makeReport {queueReport(ref,reply.title ?? "Report");if !insightBusy {inspectRef(ref,"report",thread:conversation)}}
            else if reply.chart==true && (forceChart || prefs["aiCharts"] != "off") {queueReport(ref,reply.title ?? "Chart")}
            approvedEvidence=nil;makeReport=false;research=false;forceChart=false
        }
        answeredBy=showingFacts ? "":reply.by
        if aiRemembers && !showingFacts {_=sendSetting("knowledge","show;")}
        // The facts are read from their beginning, an answer from its end.
        chat.fromStart=showingFacts || reply.review != nil;chat.offset=0
        if !showingFacts && reply.illustration==nil {resuming=false}
        let answered = !showingFacts
        showingFacts=false
        if answered {chatAnswered(reply.text)}
    }
}
private func clearChat() {
    clearFigure()
    approvedEvidence=nil;makeReport=false;research=false;forceChart=false;partial=false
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
    case "inspect":
        chat.messages.append(ChatMessage("You","/inspect "+request.text))
        chat.messages.append(ChatMessage("On this computer",response.text))
        if draft.dropFirst(9)==request.text[...] {draft=""};chat.focus();chat.offset=0;chatError=""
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
            approvedEvidence=nil;research=false;makeReport=false;forceChart=false
            clearFigure()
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
    let value=chat.messages.map{$0.speaker+"\n"+$0.text}.joined(separator:"\n\n")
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
func figureItems(_ reply:ChatMessage?=nil)->[MenuItem] {
    FigureStyle.allCases.map{style in
        MenuItem(style.title,style.command) {
            guard !busy else {return}
            var content=FigureStyle.parse(draft)?.1 ?? draft
            if let reply {
                guard draft.isEmpty else {complain("Finish your current draft first.");return}
                guard let i=chat.messages.firstIndex(where:{$0===reply}) else {return}
                let selected=reply.view.buffer.selected
                let question=i>0 && chat.messages[i-1].role=="You" ? chat.messages[i-1].text:""
                content=selected.isEmpty ? "Question: "+question+"\nAnswer: "+reply.text:selected
            }
            let next=style.command+" "+content
            guard next.utf8.count<=3500 else {complain("Select a shorter part of the answer to illustrate.");return}
            stopBrowsing();draft=next;chat.focus();chatError="";dirty()
        }
    }
}
enum CleanupScope:String {
    case both,caches,trash
    static func request(_ draft:String)->Self? {
        guard draft.utf8.count<160 else {return nil}
        let words=draft.lowercased().split{!$0.isLetter && $0 != "/"}.filter{!["my","the","please","can","you"].contains($0)}.joined(separator:" ")
        switch words {
        case "/cleanup","/cleanup both","empty trash and clear app caches","empty trash and clear caches","empty trash and clear cache","clear caches and empty trash":return .both
        case "/cleanup trash","empty trash","clear trash":return .trash
        case "/cleanup caches","clear cache","clear caches","clear app cache","clear app caches":return .caches
        default:return nil
        }
    }
    func open() {
        guard self == .caches || (!working && !editing(["Trash"])) else {return}
        newTerminal("/usr/lib/pacific-native/native-cleanup "+rawValue)
    }
}
let networkResearchNotice="Web search gets only a general topic. Codex reviews the results with your usual chat context separately. With history on, sources go to Library."
func checkNetworkSources(_ message:ChatMessage) {
    guard let topic=message.review,!busy else {return}
    guard draft.isEmpty,approvedEvidence==nil,!research,!forceChart,!makeReport else {complain("Finish the draft or clear the selected tools first.");return}
    let automatic=on("aiNetworkResearch")
    ask("Research "+topic+"?",networkResearchNotice,icon:"assistant",["Check Online","Cancel"],tick:automatic ? nil:"Always check firewall topics"){n,always in
        guard n==0,chat.messages.last===message,!busy,draft.isEmpty,answererID=="codex",aiFacts,!on("aiPrivate"),approvedEvidence==nil,!research else {return}
        if always {prefs["aiNetworkResearch"]="1"}
        let question="Check public sources about "+topic+". Is this firewall activity normal?"
        chatError=send(question,task:"chat",refresh:true)
        if chatError.isEmpty {chat.messages.append(ChatMessage("You",question));chat.focus();chat.offset=0}
    }
}
private func submitChat() {
    guard !busy else {return}
    if let scope=CleanupScope.request(draft) {
        guard approvedEvidence==nil,!research,!makeReport,!forceChart else {complain("Clear attachments and other tools before local cleanup.");return}
        draft="";scope.open();return
    }
    if draft.split(whereSeparator:{$0.isWhitespace}).first?.lowercased()=="/testapp" {chooseTest();return}
    if let (style,prompt)=FigureStyle.parse(draft) {
        guard answererID=="codex",!on("aiPrivate") else {complain("Choose Codex with private mode off for illustrated answers.");return}
        guard approvedEvidence==nil,!research,!makeReport,!forceChart else {complain("Clear attachments and other AI tools before requesting a figure.");return}
        guard !prompt.isEmpty else {complain("Enter a question after "+style.command+".");return}
        let sent=draft
        let detail=style == .plot ? "Nautica plots the numbers Codex returns. Check them against your source.":"This may use your Codex image allowance."
        ask(style.title+" with Codex?","Only the text in your draft goes online, including any copied answer. "+detail,icon:"assistant",["Create","Cancel"],tick:"Include a written explanation"){n,explain in
            guard n==0,draft==sent,answererID=="codex",!on("aiPrivate"),approvedEvidence==nil,!research,!makeReport,!forceChart else {return}
            chatError=send(prompt,task:"image",style:style,explain:explain)
            if chatError.isEmpty {chat.messages.append(ChatMessage("You",draft));draft="";chat.focus();chat.offset=0}
        }
        return
    }
    if draft.lowercased()=="/facts" {
        if aiFacts {draft="";showFacts()} else {complain("Computer facts are turned off in Nautica AI settings.")}
        return
    }
    if draft.lowercased()=="/audit" {draft="";openInsight("audit");return}
    if draft.lowercased()=="/briefing" {draft="";openInsight("briefing");return}
    if draft.lowercased().hasPrefix("/inspect ") {
        guard approvedEvidence==nil,!research,!makeReport,!forceChart else {complain("Clear attachments and other AI tools before inspecting an app.");return}
        requestLocal("inspect",0,String(draft.dropFirst(9)));return
    }
    if draft.lowercased()=="/pending" {draft="";pendingWork();return}
    if research || (approvedEvidence != nil && answererOnline) {
        let count=approvedEvidence?.images ?? 0
        let media=count>0 && answererID=="codex" ? ", reviewed text and "+imageSummary(count):" and reviewed text"
        let body=research ? "Codex can search the public web for this question. Local facts and files are excluded.":"Send your question"+media+" to "+answererName+"? The answer can include private information. No other provider will be used."
        ask("Review online sharing",body,icon:"assistant",["Send Online","Cancel"]){n,_ in if n==0 {commitChat()}}
        return
    }
    commitChat()
}
private func commitChat() {
    if draft.lowercased().hasPrefix("/report ") {makeReport=true;draft=String(draft.dropFirst(8))}
    if draft.lowercased().hasPrefix("/chart ") {forceChart=true;draft=String(draft.dropFirst(7))}
    chatError=send(draft,task:resuming ? "resume":"chat")
    if chatError.isEmpty {chat.messages.append(ChatMessage("You",draft));draft="";chat.focus();chat.offset=0}
}
/// A message that a wire brings. Returns why it could not be sent.
func chatTake(_ text:String)->String {
    guard !busy else {return "The chat is busy"}
    if browsingChats || workPanel.open {stopBrowsing()}
    let problem=send(text,task:"chat")
    if problem.isEmpty {chat.messages.append(ChatMessage("You",text));chat.offset=0;dirty()}
    return problem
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
     MenuItem("AI Tools",enabled:!busy,children:aiTools(nested:true)),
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
        MenuItem("Paste","⌘V",enabled:canPasteAttachment || !pasteboard.isEmpty){assistantShortcut(118)},
        MenuItem("Dictate Prompt…","⇧⌘D",enabled:!browsingChats && !busy){assistantShortcut(100)},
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
    case 100:
        guard !browsingChats,!busy,!workPanel.open else{return true}
        let target=conversation
        dictate {text in
            guard target==conversation,!busy,!browsingChats,!workPanel.open else{return false}
            chat.focus();chat.draft.insert(text);chat.draft.reveal=true;return true
        }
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
        } else if canPasteAttachment {
            if !fileClip.paths.isEmpty {attachAI(fileClip.paths)}
            else {
                let target=conversation
                loadClipboardMedia {path in
                    guard target==conversation,!browsingChats,!workPanel.open,overlay.isEmpty,pending==nil else {return}
                    attachAI([path])
                }
            }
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
    case 0xff1b where busy && !writingRequest && taker==nil && localRequest==nil:stopAnswer()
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
    if overlay=="writing" {suggestion?.scroll(step)}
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
    let height=b.h-drawerHeight
    let body=b.child(0,44,b.w,height-(browsingChats || workPanel.open ? 44:181))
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
        gpu.text(aiFacts ? "Ask about this computer, or anything else.":"Ask a question, paste a screenshot or drop a file here.",body.cx,body.cy-24,13,muted,center:true)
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
    let drawing=chat.messages.last.flatMap{$0.role=="You" ? FigureStyle.parse($0.text)?.0:nil}
    let waiting=appTest != nil ? "Preparing window test…":drawing.map{"Creating "+$0.title.lowercased()+" with Codex…"} ?? (localRequest != nil ? "Loading messages…":showingFacts ? "Reading the facts…":name+(makeReport ? " is preparing a report…":" is answering…"))
    let cleanup=CleanupScope.request(draft) != nil
    var hints=[String]()
    if cleanup {hints.append("Review locally in Terminal  ·  Deletion requires Pacific Admin")}
    if on("aiPrivate"){hints.append("Private")}
    if draft.hasPrefix("/testapp ") {hints.append("Choose a window and review sharing before testing with Codex")}
    if draft.hasPrefix("/inspect ") {hints.append("Local app inspection · Enter the installed app’s name")}
    if let (style,_)=FigureStyle.parse(draft) {hints.append(style.title+"  ·  Review draft before sending to Codex")}
    if makeReport {hints.append("Report")}
    if research {hints.append("Public research")}
    if forceChart {hints.append("Chart")}
    if let r=approvedEvidence {
        let count=r.images ?? 0
        let label=count>0 ? imageSummary(count)+"  ·  "+imageDestination:r.title ?? "Evidence"
        hints.append("Attached  ·  "+label+"   ×")
    }
    if approvedEvidence != nil && !busy {button(Box(b.x+12,body.bottom,b.w-26,28)){approvedEvidence=nil;chatError=""}}
    let detailLine=hints.isEmpty ? info:hints.joined(separator:"   ·   ")
    let elapsed=max(0,frame_time()-sentAt)
    let status=busy ? waiting+"   "+String(Int(elapsed))+"s":insightBusy ? "Preparing local preview…":chatError.isEmpty ? detailLine:chatError
    if busy {
        let still=on("reduceMotion")
        pulse_at(frame_time()+(still ? 1:0.032))
        let track=Box(b.x+16,body.bottom-3,b.w-32,3)
        gpu.rect(track,tint,2,0.18)
        if !still {
            let center=track.x+Int((0.5-0.5*cos(elapsed*2.7))*Double(track.w))
            gpu.clipped(track){
                for n in stride(from:86,to:0,by:-5){gpu.rect(Box(center-n,track.y,2*n,3),0x1585ff,1,0.13)}
            }
        }
    }
    gpu.text(gpu.fitted(status,b.w-42,12),b.x+20,body.bottom+15,12,muted)
    reportDrawer(b)
    chat.field(Box(b.x+17,b.y+height-109,b.w-34,58),"Message Nautica AI")
    let pick=Box(b.x+18,b.y+height-40,min(145,b.w-386),27)
    smallButton(pick,models[model].1,menu:.down,enabled:!busy){popup("assistantModel",pick.x,pick.y-(modelItems().reduce(0){$0+$1.height}+10))}
    let available=b.right-300-pick.right
    if available>=50 {smallButton(Box(pick.right+5,pick.y,min(104,available-10),27),available>=107 ? "Pending Work":"Work",enabled:!busy){pendingWork()}}
    let tools=Box(b.right-296,pick.y,96,27)
    smallButton(tools,"AI Tools",menu:.up,enabled:!busy){
        titleMenuItems=aiTools();popup("titleActions",tools.x,max(28,tools.y-titleMenuItems.reduce(10){$0+$1.height}))
    }
    smallButton(Box(b.right-192,pick.y,94,27),"Attach…",enabled:!busy && !insightBusy){chooseAttachment()}
    let local=cleanup || draft.lowercased()=="/pending" || draft.lowercased().hasPrefix("/inspect ")
    if busy && !writingRequest && taker==nil && localRequest==nil {
        smallButton(Box(b.right-90,pick.y,73,27),"Stop"){stopAnswer()}
    } else {smallButton(Box(b.right-90,pick.y,73,27),local ? "Open":"Send",enabled:(local || model != 0) && !busy && !draft.isEmpty,primary:local || model != 0){submitChat()}}
}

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

private var canPasteAttachment:Bool {
    guard typedText==nil,!browsingChats,!workPanel.open,!busy,!insightBusy else {return false}
    let paths=fileClip.paths
    return paths.isEmpty ? canPastePicture:paths.allSatisfy{isPictureFile($0)}
}
func chooseAttachment(){
    guard !busy else {return}
    FinderSheet.present(title:"Review attachment",format:"Documents, images and captures",includeBinary:true,accepts:{name in
        let ext=ending(name)
        return isPictureFile(name) || ["txt","md","log","csv","tsv","json","xml","yaml","yml","conf","swift","py","js","html","css","cef","pdf","docx","xlsx","pcap","pcapng","svg"].contains(ext)
    }){path,_ in
        guard !OtherPlace.has(path) || isPictureFile(path) else {return "Copy the attachment to a Nautica folder first."}
        attachAI([path]);return nil
    }
}
func attachAI(_ paths:[String]){
    guard !busy,!paths.isEmpty,paths.count<=5 else {complain("Wait for the current reply or choose up to five files.");return}
    var q=InsightRequest("attach");q.paths=paths;q.query=String(draft.prefix(400))
    let target=conversation
    insight(q){r in
        guard conversation==target else {return}
        displayInsight(r)
    }
}
func explainAudit(_ report:Insight){
    guard !busy,draft.isEmpty,approvedEvidence==nil else {complain("Finish your current draft or remove the attachment first.");return}
    openPage("assistant");prepareChat()
    approvedEvidence=report
    editQuestion("Explain this security audit in plain language. Prioritize changes, distinguish unknowns from risks and suggest safe next checks.")
}
func editQuestion(_ text:String){
    if !busy && draft.isEmpty {draft=text;chat.focus()}
    else {complain("Finish your current draft first.")}
}
private func stopAnswer() {
    if stopAppTest() {return}
    var q=InsightRequest("cancel");q.number=generation
    if !insightBusy {insight(q){_ in}}
    generation+=1;failRequest("Stopped. Your draft is ready.")
}
private func aiTools(nested:Bool=false)->[MenuItem] {
    // File → AI Tools already uses the one submenu level.
    let illustrated=nested ? MenuItem("Illustrated answer…"){titlePopup(Box(pointerX,pointerY,0,0),figureItems())}
        :MenuItem("Illustrated answer",children:figureItems())
    let ref=chat.reply?.ref ?? ""
    let last=chat.messages.last{$0.role=="You"}?.text ?? ""
    let local=[MenuItem("System health",enabled:aiFacts){openInsight("health")},
               MenuItem("Computer facts",enabled:aiFacts){showFacts()},
               MenuItem("Firewall activity"){openInsight("traffic")},
               MenuItem("LAN honeypot…",enabled:!on("aiMuteSecurity")){openInsight("trap")},
               MenuItem("Simulated slowdown"){openInsight("simulation")},
               MenuItem("UniFi Network"){openInsight("snapshot")},
               MenuItem("Site Manager",enabled:!on("aiPrivate")){openInsight("isp")},
               .divider,MenuItem("Configure UniFi…"){setupRouter()},
               MenuItem("Configure Site Manager…",enabled:!on("aiPrivate")){setupRouter("isp")}]
    return [MenuItem("Test an App…"){chooseTest()},
            MenuItem("Inspect App Build…"){editQuestion("/inspect ")},
            MenuItem("Review Cleanup in Terminal…"){CleanupScope.both.open()},
            .divider,MenuItem("Prepare report",checked:makeReport){makeReport.toggle()},
            MenuItem("Include a chart",checked:forceChart){forceChart.toggle()},
            illustrated,
            MenuItem("Public research · Codex",enabled:answererID=="codex" && !on("aiPrivate") && approvedEvidence==nil && !resuming,checked:research){research.toggle()},
            MenuItem("Review attachment",enabled:approvedEvidence != nil){if let r=approvedEvidence {displayInsight(r)}},
            .divider,MenuItem("Extensions",children:local),
            MenuItem("Security audit"){openInsight("audit")},
            MenuItem("Daily briefing"){openInsight("briefing")},
            MenuItem("Activity and alerts",children:insightFilters.map{key,title in MenuItem(title){openInsight(key)}}),
            MenuItem("Report library"){openInsight("library")},.divider,
            MenuItem("Report from reply",enabled:!ref.isEmpty){inspectRef(ref,"report",thread:conversation)},
            MenuItem("Bookmark reply",enabled:!ref.isEmpty && aiRemembers && !on("aiPrivate")){inspectRef(ref,"bookmark",thread:conversation)},
            MenuItem("Retry question",enabled:!last.isEmpty && draft.isEmpty){draft=last;submitChat()},
            MenuItem("Copy Chat",enabled:!chat.messages.isEmpty){copyChat()},
            MenuItem("Pending Work"){pendingWork()}]
}

private(set) var appTest:AppTest?
private func finishAppTest() {
    let test=appTest;appTest=nil;test?.finish()
}
@discardableResult func stopAppTest()->Bool {
    guard appTest != nil else {return false}
    generation+=1;failRequest("App test stopped. Check the window for any changes.")
    return true
}
private func chooseTest() {
    guard !busy else {return}
    guard answererID=="codex",!on("aiPrivate") else {complain("Select Codex and turn off Private mode to test an app.");return}
    guard approvedEvidence==nil,!research,!makeReport,!forceChart else {complain("Clear attachments and other AI tools before testing.");return}
    guard desktopAccess else {
        ask("Desktop access is off","In Software Update, turn on “Let AI use this desktop” if you want to test an app. You’ll still approve each test.",icon:"assistant",["Settings…","Cancel"]){n,_ in if n==0 {settingsPage("update")}}
        return
    }
    let command="/testapp "
    let prompt=draft.lowercased().hasPrefix(command) ? String(draft.dropFirst(command.count)):draft.lowercased()=="/testapp" ? "":draft
    guard prompt.contains(where:{!$0.isWhitespace}) else {
        let last=chat.messages.last{$0.role=="You"}?.text ?? ""
        draft=last.hasPrefix(command) ? last:command+last
        chat.focus();dirty();return
    }
    let sent=draft
    let choices=AppTest.choices{target in
        guard !busy,draft==sent,answererID=="codex",!on("aiPrivate"),desktopAccess else {return}
        appTest=target
        chatError=send(prompt,task:"appTest")
        if chatError.isEmpty {
            chat.messages.append(ChatMessage("You",command+prompt));draft="";chat.focus();chat.offset=0
        } else {appTest=nil}
    }
    guard choices.count>2 else {complain("Open the app to test in a regular window first.");return}
    let b=windowBox("assistant") ?? full
    titleMenuItems=choices;popup("titleActions",b.cx-145,max(30,b.cy-choices.count*12))
}
