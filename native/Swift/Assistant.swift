import PacificNativeKit
import FoundationEssentials
import Glibc

private let models=[("gpt-oss:20b","GPT-OSS 20B"),("mimo-v2.6:9b","MiMo 9B"),("qwen3.6:35b","Qwen 3.6 35B"),("gemma4:12b","Gemma 4 12B"),("bonsai-2:27b","Bonsai 2 27B"),("qwen3.8:27b","Qwen 3.8 27B"),("qwen3.5:2b","Qwen 3.5 2B")]
private var installedModels:[Int] {
    let local=(prefs["installedModels"] ?? "").split(separator:",").map(String.init)
    return models.indices.filter{local.contains(models[$0].0)}
}
private var writingModel=1,rate=0
func setupAssistant() {
    let choices=installedModels
    model=choices.first ?? 0
    if !choices.contains(writingModel) {writingModel=model}
}
func closeAssistant() {
    clearChat()
    if busy && !writingRequest {generation+=1;busy=false}
}
let writingTools=[("proof","Check Spelling & Grammar"),("phrase","Improve Phrasing"),("short","Make Shorter"),("formal","Make Professional")]
private var model=0, generation=0, conversation=0, busy=false, sentAt=0.0
private var draft="", chatError="", chatOffset=0, chatLimit=0
private var transcript=[(String,String)]()
private struct Request:Encodable {let model,task,text:String;let id,session:Int}
private struct Response:Decodable {let id,rate:Int;let text,error:String}
private struct Suggestion {
    let owner:Editor, revision:Int, range:Range<Int>, original:String, task:String, title:String
    var result="", error=""
    var current:Bool {editor===owner && isEditor(page) && owner.buffer.revision==revision && owner.buffer.selection==range && owner.buffer.selected==original}
}
private var suggestion:Suggestion?
private var reviewOffset=0,reviewLimit=0,writingRequest=false
func modelItems()->[MenuItem] {
    models.enumerated().map { i,item in
        let local=installedModels.contains(i)
        return MenuItem(item.1,local ? "":"Not installed",enabled:!busy && local,checked:i==model){
            if model != i {model=i;conversation+=1;chatError="";rate=0}
        }
    }
}
func writingItems()->[MenuItem] {
    var items=writingTools.map { task,title in
        MenuItem(title,enabled:!editor.buffer.selection.isEmpty && !busy){
            let b=editor.buffer
            suggestion=Suggestion(owner:editor,revision:b.revision,range:b.selection,original:b.selected,task:task,title:title)
            reviewOffset=0;overlay="writing"
        }
    }
    items += [.divider,MenuItem("Open Pacific AI"){openPage("assistant")}]
    return items
}
private func send(_ input:String,task:String)->String {
    guard !busy else {return "Wait for the current reply."}
    guard input.contains(where:{!$0.isWhitespace}) else {return "Enter some text first."}
    generation+=1
    let choice=task=="chat" ? model:writingModel
    guard installedModels.contains(choice) else {return "No supported local model installed."}
    let request=Request(model:models[choice].0,task:task,text:input,id:generation,session:conversation)
    guard input.utf8.count<=3500,let data=try? JSONEncoder().encode(request),data.count<4096 else {
        return "Passage too long. Use a shorter selection (up to 3,500 UTF-8 bytes)."
    }
    guard sendSetting("assistant",String(decoding:data,as:UTF8.self)) else {return "The local assistant service is unavailable."}
    busy=true;writingRequest=task != "chat";sentAt=frame_time()
    return ""
}
private func failRequest(_ error:String) {
    busy=false
    if writingRequest {suggestion?.error=error} else {chatError=error}
}
func assistantTick() {
    if busy && frame_time()-sentAt>110 {failRequest("Ollama took too long. Try a shorter request.")}
}
func receiveAssistant() {
    guard busy else {return}
    guard let fp=fopen("/run/assistant/status","r") else {failRequest("Reply unavailable.");return}
    defer {fclose(fp)}
    var data=[UInt8](repeating:0,count:65536)
    let size=data.withUnsafeMutableBytes{fread($0.baseAddress,1,$0.count,fp)}
    guard size<data.count,let reply=try? JSONDecoder().decode(Response.self,from:Data(data.prefix(size))) else {
        failRequest("The assistant could not process that request.");return
    }
    guard reply.id==generation else {return}
    busy=false
    if !reply.error.isEmpty {failRequest(reply.error);return}
    if writingRequest {suggestion?.result=reply.text;reviewOffset=0}
    else {
        rate=reply.rate
        transcript.append((models[model].1,reply.text));chatOffset=0;chatError=""
        if transcript.count>12 {transcript.removeFirst(transcript.count-12)}
    }
}
private func clearChat() {
    conversation+=1;rate=0;transcript=[];draft="";chatError="";chatOffset=0
}
private func submitChat() {
    guard !busy else {return}
    chatError=send(draft,task:"chat")
    if chatError.isEmpty {transcript.append(("You",draft));draft="";chatOffset=0}
}
func assistantShortcut(_ key:Int32) {
    if key==110 && !busy {clearChat()}
    if key==118 && (draft.utf8.count+pasteboard.utf8.count<=3500) {draft+=pasteboard}
    if key==99,let last=transcript.last,last.0 != "You" {pasteboard=last.1}
    dirty()
}
func assistantKey(_ key:Int32,_ code:Int32) {
    switch key {
    case 0xff08:if !draft.isEmpty {draft.removeLast()}
    case 0xff0d,0xff8d:if shift_pressed() != 0 {if draft.utf8.count<3500 {draft+="\n"}} else {submitChat()}
    case 0xff52,0xff55:scrollAssistant(-3)
    case 0xff54,0xff56:scrollAssistant(3)
    default:
        if code>=32 && code != 127,let scalar=Unicode.Scalar(Int(code)),draft.utf8.count+scalar.utf8.count<=3500 {draft.unicodeScalars.append(scalar)}
    }
    dirty()
}
func scrollAssistant(_ step:Int) {
    if overlay=="writing" {reviewOffset=max(0,min(reviewLimit,reviewOffset+step))}
    else {chatOffset=max(0,min(chatLimit,chatOffset-step))}
    dirty()
}

private func wrap(_ text:String,_ width:Int)->[String] {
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
    gpu.icon("assistant",b.cx-46,b.y+22,23)
    gpu.text("Pacific AI",b.cx+12,b.y+22,14,ink,true,center:true)
    smallButton(Box(b.right-106,b.y+9,92,26),"New Chat",enabled:!busy){clearChat()}
    let body=b.child(0,44,b.w,b.h-181)
    gpu.paint(body,colors.pane)
    gpu.rect(body.child(0,0,b.w,1),stroke)
    gpu.rect(body.child(0,body.h-1,b.w,1),stroke)
    if transcript.isEmpty {
        gpu.icon("assistant",body.cx,body.cy-34,58)
        gpu.text("How can I help?",body.cx,body.cy+15,20,ink,true,center:true)
        gpu.text("Ask a question or paste text from a Native app.",body.cx,body.cy+44,13,muted,center:true)
    } else {
        var lines=[(String,Bool)]()
        for (role,value) in transcript {
            lines.append((role,true))
            lines+=wrap(value,b.w-56).map{($0,false)}
            lines.append(("",false))
        }
        let visible=max(1,(body.h-15)/19)
        chatLimit=max(0,lines.count-visible)
        let first=max(0,chatLimit-chatOffset)
        for i in first..<min(lines.count,first+visible) {
            gpu.text(lines[i].0,b.x+24,body.y+18+(i-first)*19,13,lines[i].1 ? muted:ink,lines[i].1,limit:b.w-45)
        }
        if chatLimit>0 {
            let h=max(22,body.h*visible/lines.count)
            gpu.rect(Box(b.right-9,body.y+(body.h-h)*first/chatLimit,5,h),muted,3,0.6)
        }
    }
    let detail=rate>0 ? "Ollama  ·  Local generation  ·  \(rate) tokens/s":"Ollama  ·  Local model  ·  Chat stays in this session"
    let status=busy ? "Waiting for Ollama…":chatError.isEmpty ? detail:chatError
    gpu.text(gpu.fitted(status,b.w-42,12),b.x+20,body.bottom+15,12,muted)
    let input=Box(b.x+17,b.bottom-109,b.w-34,58)
    card(input,10,colors.pane.rgb,page=="assistant" ? tint:stroke)
    button(input){}
    if draft.isEmpty {gpu.text("Message Pacific AI",input.x+12,input.y+18,13,muted)}
    else {
        let rows=wrap(draft,input.w-28)
        for (i,line) in rows.suffix(2).enumerated() {gpu.text(line,input.x+12,input.y+18+19*i,13,ink)}
    }
    let pick=Box(b.x+18,b.bottom-40,145,27)
    smallButton(pick,models[model].1+"   ↓",enabled:!busy){popup("assistantModel",pick.x,pick.y-(models.count*22+10))}
    smallButton(Box(b.right-210,pick.y,111,27),"Copy Reply",enabled:transcript.last?.0 != "You" && !transcript.isEmpty){assistantShortcut(99)}
    smallButton(Box(b.right-90,pick.y,73,27),"Send",enabled:!busy && !draft.isEmpty,primary:true){submitChat()}
}

func writingReview() {
    guard let edit=suggestion else {overlay="";return}
    let w=min(756,width-24),h=min(437,height-52),b=Box((width-w)/2,(height-h)/2,w,h)
    button(full){};gpu.rect(full,0,0,0.16)
    sheet(b)
    gpu.icon("assistant",b.x+33,b.y+30,29)
    gpu.text(edit.title,b.x+56,b.y+30,16,ink,true)
    smallButton(Box(b.right-164,b.y+16,145,28),models[writingModel].1+"   ›",enabled:!busy && edit.result.isEmpty && installedModels.count>1){
        let options=installedModels
        if let i=options.firstIndex(of:writingModel) {writingModel=options[(i+1)%options.count]}
    }
    let half=(b.w-52)/2,visible=max(1,(b.h-184)/19)
    let columns=[wrap(edit.original,half-25),wrap(edit.result,half-25)]
    reviewLimit=max(0,max(columns[0].count,columns[1].count)-visible)
    reviewOffset=min(reviewLimit,reviewOffset)
    for i in 0...1 {
        let r=b.child(20+(half+12)*i,84,half,h-161)
        gpu.text(i==0 ? "Selected Text":"Suggestion",r.x+2,r.y-15,13,ink,true)
        card(r,9,colors.pane.rgb,stroke)
        let start=min(reviewOffset,max(0,columns[i].count-visible))
        for (n,line) in columns[i].dropFirst(start).prefix(visible).enumerated() {gpu.text(line,r.x+12,r.y+19+n*19,13,ink)}
        if i==1 && edit.result.isEmpty {gpu.text(busy ? "Waiting for Ollama…":"Review the result here",r.cx,r.cy,13,muted,center:true)}
    }
    let info=edit.error.isEmpty ? (edit.result.isEmpty ? "Only the selected text goes to local Ollama.":"Review before replacing. Undo is available.") : edit.error
    gpu.text(gpu.fitted(info,b.w-40,12),b.x+20,b.bottom-59,12,muted)
    smallButton(Box(b.right-219,b.bottom-42,88,28),"Cancel"){suggestion=nil;overlay=""}
    smallButton(Box(b.right-121,b.bottom-42,101,28),edit.result.isEmpty ? "Generate":"Replace",enabled:!busy && edit.current,primary:true){
        guard edit.current else {return}
        if edit.result.isEmpty {suggestion?.error=send(edit.original,task:edit.task);return}
        guard edit.owner.buffer.replaceSelection(edit.result) else {suggestion?.error="The result exceeds the document size limit.";return}
        edit.owner.reveal=true;suggestion=nil;overlay=""
    }
}
func closeWriting() {suggestion=nil;overlay=""}
