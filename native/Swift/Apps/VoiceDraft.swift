import Glibc
import PacificNativeKit

private struct VoiceDraft {
    let window:String,serial:String,insert:(String)->Bool
    var phase="probe"
}
private var voiceDraft:VoiceDraft?
private func voiceRequest(_ request:VoiceDraft,_ verb:String)->Bool {
    sendSetting("recorder","voice "+request.serial+" "+verb+";")
}
private func forgetVoice(_ request:VoiceDraft) {
    guard voiceDraft?.serial==request.serial else{return}
    voiceDraft=nil
    _=voiceRequest(request,"cancel")
}
private func waiting(_ request:VoiceDraft,_ verb:String,_ title:String,_ detail:String) {
    guard page==request.window,voiceRequest(request,verb) else {
        forgetVoice(request);complain("Dictation is unavailable.");return
    }
    voiceDraft?.phase=verb
    ask(title,detail,over:request.window,icon:"recorder",["Cancel"]){_,_ in forgetVoice(request)}
}
func dictate(_ insert:@escaping (String)->Bool) {
    guard voiceDraft==nil,!asking else{return}
    let request=VoiceDraft(window:page,serial:String(Int.random(in:1...Int.max)),insert:insert)
    voiceDraft=request
    waiting(request,"probe","Checking dictation…","Checking the offline speech files.")
}
func receiveVoice(_ row:[String]) {
    guard let v=voiceDraft,row.count==5,row[0]=="voice",row[1]==v.serial else{return}
    let target=v.window
    guard page==target,questions[target]?.icon=="recorder" else {
        if questions[target]?.icon=="recorder"{questions[target]=nil}
        forgetVoice(v);dirty();return
    }
    func askVoice(_ title:String,_ note:String,_ button:String,_ action:@escaping ()->Void) {
        voiceDraft?.phase="confirm"
        ask(title,note,over:target,icon:"recorder",[button,"Cancel"]){choice,_ in
            if choice==0 && page==target{action()}else{forgetVoice(v)}
        }
    }
    switch row[2] {
    case "missing" where v.phase=="probe":
        askVoice("Set up offline dictation?","Download the English Whisper model and CPU runtime (152 MB) from Hugging Face and Arch Linux. The microphone stays off during setup.","Download"){
            waiting(v,"setup","Preparing dictation…","Downloading and checking the local speech model.")
        }
    case "ready" where v.phase=="probe" || v.phase=="setup":
        askVoice("Dictate a prompt?","Use the microphone once, for up to 30 seconds. English speech is transcribed on this computer. Review the text before inserting it.","Start"){
            waiting(v,"start","Opening microphone…","Waiting for the selected input.")
        }
    case "listening" where v.phase=="start" || v.phase=="listening":
        let detail="Microphone on  ·  "+row[3]+" / 30 seconds\nSpeak now. Press Return to finish or Esc to discard."
        if v.phase=="start" {
            askVoice("Listening…",detail,"Finish"){
                waiting(v,"finish","Transcribing…","The microphone is off. Processing speech locally.")
            }
            voiceDraft?.phase="listening"
        } else if questions[target]?.detail != detail{questions[target]?.detail=detail;dirty()}
    case "decoding" where v.phase != "decoding":
        voiceDraft?.phase="decoding"
        ask("Transcribing…","The microphone is off. Processing speech locally.",over:target,icon:"recorder",["Cancel"]){_,_ in forgetVoice(v)}
    case "draft":
        forgetVoice(v)
        let text=row[4]
        func insert(_ value:String)->String? {
            guard !value.isEmpty,!value.contains(where:{$0.isNewline || $0.unicodeScalars.contains{($0.value<32 || (127...159).contains($0.value))}}) else{return "Enter a single line."}
            guard page==target,v.insert(value) else{return "The original input is no longer available."}
            dirty();return nil
        }
        if text.utf8.count<=NameEntry.limit {
            showPrompt("Review voice command","Insert the draft, then send it when ready.","Insert",text,over:target,insert)
            questions[target]?.form?.entry.selected=false
        }else{
            ask("Insert voice draft?",String(text.prefix(240))+(text.count>240 ? "…":"")+"\nReview the full text before sending.",over:target,icon:"recorder",["Insert","Cancel"]){i,_ in
                if i==0,let problem=insert(text){complain(problem)}
            }
        }
    case "error":
        forgetVoice(v)
        ask("Dictation stopped",row[4],over:target,icon:"recorder",["OK"]){_,_ in}
    default:break
    }
}
