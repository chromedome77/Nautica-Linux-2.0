import PacificNativeKit
import Glibc

private var account="",notice="",mailCommand="",inSettings=false,since=0.0
private var resumeShare:(()->Void)?
private var free:Bool {mailCommand.isEmpty}

@discardableResult private func requestMail(_ fields:String...)->Bool {
    let packet=fields.joined(separator:"\t")
    guard free,packet.utf8.count<4096,sendSetting("mail",packet) else {complain("Email service is busy or unavailable.");return false}
    mailCommand=fields[0];since=frame_time();notice=["send":"Sending…","save":"Checking Gmail…","prepare":"Preparing…"][mailCommand] ?? "Checking…"
    return true
}

func mailNavigation() {
    if !free && frame_time()-since>95 {
        notice=mailCommand=="send" ? "Delivery unconfirmed. Check Gmail before retrying.":"Email timed out."
        mailCommand="";resumeShare=nil
    }
    let visible=page=="settings" && pane=="email"
    if visible && !inSettings && free {requestMail("refresh")}
    inSettings=visible
}
private func valid(_ text:String)->Bool {
    let pieces=text.split(separator:"@",omittingEmptySubsequences:false)
    return pieces.count==2 && !pieces[0].isEmpty && pieces[1].contains(".") && text.utf8.count<=150 &&
        text.utf8.allSatisfy{(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [37,43,45,46,64,95].contains($0)}
}
private func setupGmail() {
    showPrompt("Gmail account","Use your full Google email address with 2-Step Verification.","Continue",account,label:"Email address"){sender in
        guard valid(sender) else {return "Enter a valid email address."}
        showPrompt("Google app password","Enter the 16-character app password from your Google Account. It will be verified with Gmail and saved in your keyring.","Verify & Save","",label:"App password",secure:true){pw in
            let value=pw.filter{$0 != " "}
            guard value.utf8.count==16,value.utf8.allSatisfy({(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)}) else {return "Use the 16 characters from Google."}
            return requestMail("save",sender,value) ? nil:"Try again when Email is available."
        }
        return nil
    }
}
func mailPane()->[PrefSection] {
    let row:PrefRow={r in
        gpu.text(gpu.fitted(account.isEmpty ? "Send with Gmail":account,r.w-165,14),r.x+13,r.cy,14,ink)
        smallButton(r.child(r.w-138,9,125,27),account.isEmpty ? "Set Up Gmail…":"Change…",enabled:free,primary:true,id:ControlID(ControlScope("settings",pane),"setupGmail"),setupGmail)
    }
    var items=[row,prefAction(notice,"Refresh",enabled:free){requestMail("refresh")}]
    if !account.isEmpty {
        items.append(prefAction("Google app password","Remove…",enabled:free){
            ask("Remove Gmail?","Remove the saved app password from this keyring. To revoke it, visit your Google Account.",["Remove","Cancel"],destroys:true){i,_ in
                if i==0 {requestMail("forget",account)}
            }
        })
    }
    return [("Gmail",items),("Sending Mail",[readout("Account security","2-Step Verification"),
        readout("Delivery","Gmail over TLS"),readout("Before sending","Review every message"),
        readout("Attachments","One file up to 16 MiB")])]
}

func shareText(_ name:String,_ body:String) {
    guard !body.isEmpty,body.utf8.count<=1<<20 else {complain("Choose a nonempty document up to 1 MiB.");return}
    compose(name,body,"")
}
func shareFile(_ key:String,_ name:String,edited:Bool=false) {
    guard key.hasPrefix("local:") || isOtherFile(key) || key.hasPrefix("preview:") else {complain("Select one file to email.");return}
    if edited {complain("Save your edits before emailing this picture.");return}
    compose(name,"",key)
}
private func compose(_ name:String,_ body:String,_ key:String) {
    guard free else {complain("Please wait for Email.");return}
    if account.isEmpty {
        if requestMail("refresh") {resumeShare={compose(name,body,key)}}
        return
    }
    showPrompt("Email","From "+account+". "+(key.isEmpty ? "Send the current document as plain text.":"Attach the saved file."),"Continue","",label:"To"){to in
        guard valid(to) else {return "Enter one email address."}
        showPrompt("Subject","To "+to,"Review",String(name.prefix(120)),label:"Subject"){subject in
            guard !subject.isEmpty,subject.count<=120 else {return "Enter a subject up to 120 characters."}
            func prepare(_ note:String)->String? {
                guard free,let file=fopen("/run/mail/body","w") else {return "Email is unavailable."}
                let length=note.utf8.count
                let written=note.withCString{fwrite($0,1,length,file)}
                guard fclose(file)==0,written==length,requestMail("prepare",to,subject,key) else {
                    _=truncate("/run/mail/body",0);return "Couldn’t prepare the message."
                }
                return nil
            }
            if !key.isEmpty {
                showPrompt("Add a note","Send a short message with the attachment.","Review","",label:"Optional message",prepare)
                return nil
            }
            return prepare(body)
        }
        return nil
    }
}

func receiveMail() {
    let verb=mailCommand,resume=resumeShare
    resumeShare=nil
    mailCommand=""
    guard let row=readRows("/run/mail/status").first else {notice="Email unavailable.";return}
    if row.count==6,row[0]=="review",verb=="prepare",row[1]==account {
        notice="Awaiting review."
        if alerting {requestMail("cancel");return}
        func wrapped(_ value:String)->String {
            var text=""
            for (i,c) in value.enumerated() {if i>0 && i%20==0 {text+=" "};text.append(c)}
            return text
        }
        let info="From "+wrapped(account)+"  •  To "+wrapped(row[2])+"  •  Subject “"+wrapped(row[3])+"”  •  "+wrapped(row[4])
        ask("Send this email?",info,over:"",icon:"settings",["Send","Cancel"],tick:"I checked the recipient"){i,checked in
            if i==0 && checked {requestMail("send",row[5])}
            else {requestMail("cancel");if i==0 {complain("Email cancelled. Check the recipient before sending.")}}
        }
    } else if row.count==3,row[0]=="mail" {
        account=row[1];notice=row[2]
        if let resume,verb=="refresh",!asking {
            if account.isEmpty {settingsPage("email")} else {resume()}
        }
        if ["send","prepare","save"].contains(verb) {postNotice("Email",notice,"settings:email")}
    } else {notice="Email service unavailable.";complain(notice)}
}
