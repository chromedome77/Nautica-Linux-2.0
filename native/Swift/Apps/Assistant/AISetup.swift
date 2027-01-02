import PacificNativeKit

private var suggestedTypes=Set<String>()
func suggestSwift(_ kind:String,opened:Bool) {
    guard !kind.isEmpty,kind.utf8.count<120,kind.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || "/-.+_".contains($0))}) else {return}
    guard !opened || !suggestedTypes.contains(kind) else {return}
    suggestedTypes.insert(kind)
    postNotice(opened ? "Opened with a Linux app":"No compatible app found","Draft a Swift app for "+kind+"?","build:"+kind,quiet:true)
}

func draftViewer(_ kind:String) {
    let prompt="Build a Swift viewer for "+kind+" using Pacific AppKit. Register its document types, open files read-only by default and test it with sample files."
    ask("Build a Swift app?","Review a request for "+kind+". Only the file type is included. You can choose an AI provider before sending.",icon:"assistant",["Review Draft","Copy Request","Cancel"]) {index,_ in
        if index==1 {pasteboard=prompt;message="Request copied."}
        if index==0 {reviewDraft(prompt)}
    }
}

private struct AIOption {
    let title,detail:String
    let steps:[String]
    let id:String
}
private let choicesAI=[
    AIOption(title:"Claude",detail:"Online • Claude Code account",steps:["Install Claude Code if needed. Open Terminal and type claude.","Sign in with the account you want Pacific to use.","Return here to test. Your account’s usage limits apply."],id:"claude"),
    AIOption(title:"Codex",detail:"Online • Codex CLI account",steps:["Install Codex CLI if needed. Open Terminal and type codex.","Follow the sign-in link in Terminal, then return here.","The test uses your signed-in account. Usage limits apply."],id:"codex"),
    AIOption(title:"Ollama",detail:"Local • Verified on this computer",steps:["Start the Ollama service and choose a local model below.","If needed, run ollama pull followed by the model name in Terminal.","A download can be large. Pacific checks the model before use."],id:"ollama"),
    AIOption(title:"LM Studio",detail:"Local • Desktop model server",steps:["Open LM Studio, download a chat model and load it.","In Developer, start the local server on port 1234.","Pacific uses the first available chat model on 127.0.0.1."],id:"lmstudio"),
    AIOption(title:"Other workflow",detail:"Advanced • Chat completions API",steps:["Use a compatible server or a local adapter for your workflow.","Set base_url and model in ~/.config/pacific/ai.json.","See /usr/share/doc/pacific-native/AI.md for an example."],id:"workflow")]
private final class Setup {
    var stage=0,choice=0,local=0
    var waiting=false,verified=false,error=""
    let back:String
    init(_ back:String){self.back=back}
    var option:AIOption {choicesAI[choice]}
    var locals:[Int] {
        let list=models.indices.filter{$0>0 && models[$0].0.contains(":")}
        return list.filter{installedModels.contains($0)}+list.filter{!installedModels.contains($0)}
    }
    var index:Int {option.id=="ollama" ? locals[local]:models.firstIndex{$0.0==option.id} ?? 0}
    func advance() {
        if stage<2 {stage+=1}
        else if verified {
            assignProvider(models[index].0)
            cancelAISetup()
        } else {
            waiting=true;error=""
            testProvider(index){[weak self] error in
                self?.waiting=false;self?.verified=error.isEmpty;self?.error=error;dirty()
            }
        }
        dirty()
    }
}
private var setupAI:Setup?
func connectAI(){
    setupAI=Setup(overlay=="writing" ? "writing":"")
    popup("aiSetup")
}
func cancelAISetup(){overlay=setupAI?.back ?? "";setupAI=nil;dirty()}
func drawAISetup(){
    guard let setup=setupAI else {overlay="";return}
    let w=min(562,width-32),h=min(454,height-40)
    button(full){};gpu.rect(full,0,0,0.18)
    let b=movableSheet(Box((width-w)/2,(height-h)/2,w,h),60)
    let x=b.x+26
    let step=setup.stage,option=setup.option
    gpu.icon("assistant",x+14,b.y+33,29)
    gpu.text("Set up Nautica AI",x+39,b.y+33,17,ink,true)
    gpu.text("Step \(step+1) of 3",b.right-101,b.y+33,12,muted)
    let lane=(w-56)/3
    for i in 0..<3 {gpu.rect(Box(x+i*(lane+2),b.y+61,lane,3),i<=step ? tint:stroke,1)}
    let title=step==0 ? "Where should AI run?":step==1 ? "Connect "+option.title:setup.verified ? "Your connection works":"Test before using your data"
    gpu.text(title,x,b.y+93,19,ink,true)
    func line(_ text:String,_ y:Int,_ color:Int){
        gpu.text(gpu.fitted(text,w-54,13),x,b.y+y,13,color)
    }
    if step==0 {
        line("Choose a service you already use, or keep requests on this computer.",120,muted)
        for (i,item) in choicesAI.enumerated() {
            let r=Box(x,b.y+144+i*46,w-52,40),active=setup.choice==i
            let over=button(r){setup.choice=i;dirty()}
            card(r,8,colors.pane.rgb,active ? tint:stroke)
            if active || over {gpu.rect(r,tint,8,active ? 0.09:0.045)}
            gpu.rect(Box(r.x+14,r.cy-7,14,14),active ? tint:stroke,7)
            gpu.rect(Box(r.x+(active ? 18:15),r.cy-(active ? 3:6),active ? 6:12,active ? 6:12),colors.pane.rgb,6)
            gpu.text(item.title,r.x+40,r.cy,14,ink,true)
            gpu.text(item.detail,r.x+201,r.cy,12,muted,limit:r.w-210)
        }
    } else if step==1 {
        line(option.detail,120,muted)
        for (i,text) in option.steps.enumerated(){line("\(i+1).  "+text,167+i*40,ink)}
        if option.id=="ollama" {
            let id=models[setup.index].0
            smallButton(Box(x,b.y+275,210,30),id+"   ›"){setup.local=(setup.local+1)%setup.locals.count;dirty()}
            smallButton(Box(x+225,b.y+275,174,30),"Copy Install Command"){pasteboard="ollama pull "+id}
        }
        line("Keep passwords and keys in the provider’s own sign-in screen.",345,muted)
    } else {
        line("Provider   "+option.title+"   ·   "+models[setup.index].1,124,tint)
        line("The test asks for “Ready”. It sends no document or computer facts.",158,ink)
        line("Nautica AI uses your questions and the context you attach.",196,ink)
        line("Editor shows the request and any source text before sending.",222,ink)
        line("Finder prepares a draft. You decide whether to send it.",248,ink)
        line("Manage conversation memory and computer facts in AI settings.",274,muted)
        if ["codex","claude"].contains(option.id) {line("Chat can retry with the other signed-in service, then locally.",296,muted)}
        let info=setup.waiting ? "Waiting for a reply…":setup.verified ? "Ready. Choose Use This AI to save this connection.":setup.error
        for (i,row) in assistantWrap(info,w-55).prefix(3).enumerated(){line(row,317+i*19,setup.verified ? tint:ink)}
    }
    let y=b.bottom-50
    smallButton(Box(x,y,82,29),"Cancel"){cancelAISetup()}
    if step>0 {smallButton(Box(b.right-278,y,81,29),"Back",enabled:!setup.waiting){setup.stage-=1;setup.verified=false;setup.error="";dirty()}}
    let action=step<2 ? "Continue":setup.verified ? "Use This AI":"Test Connection"
    smallButton(Box(b.right-184,y,158,29),action,enabled:!setup.waiting,primary:true){setup.advance()}
}
