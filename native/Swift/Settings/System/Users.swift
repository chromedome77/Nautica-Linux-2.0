import PacificNativeKit

private struct LocalUser {
    let uid,name,full,shell:String,admin,me,primary:Bool
    var label:String {full==name ? name:full+"  ·  "+name}
    var role:String {admin ? "Administrator":"Standard"}
}
private var accounts=[LocalUser](),loginShells=[String](),selectedUID=""
var viewingMyAccount:Bool {accounts.contains{$0.uid==selectedUID && $0.me}}
func myAccount() {
    selectedUID=accounts.first(where:{$0.me})?.uid ?? ""
    settingsPage("users")
    scroll=0
}
func receiveUsers(_ rows:[[String]]) {
    accounts=rows.compactMap { row in
        guard row.count==8,row[0]=="account",Int(row[1]) != nil else {return nil}
        return LocalUser(uid:row[1],name:row[2],full:row[3],shell:row[4],admin:row[5]=="1",me:row[6]=="1",primary:row[7]=="1")
    }
    loginShells=rows.filter{$0.count==2 && $0[0]=="shell"}.map{$0[1]}
    if !accounts.contains(where:{$0.uid==selectedUID}) {selectedUID=accounts.first(where:{$0.me})?.uid ?? accounts.first?.uid ?? ""}
}

func userMenuItems()->[MenuItem] {
    func display(_ name:String,_ login:String)->String {
        let clean=name.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        return clean.isEmpty || clean=="-" ? login:clean
    }
    let current=MenuItem(display(user,"Guest"),checked:true)
    guard userListReady,let me=accounts.first(where:{$0.me}) else {return [current]}
    let names=accounts.map{display($0.full,$0.name)}
    let counts=Dictionary(grouping:names,by:{$0}).mapValues(\.count)
    return zip(accounts,names).map { person,name in
        let label=counts[name]==1 ? name:person.name
        let active=person.uid==me.uid
        return MenuItem(label,checked:active) {
            if !active {askToSwitchUser(person.name)}
        }
    }
}

func userSections(_ status:String,_ busy:Bool,_ token:String,_ refresh:@escaping ()->Void)->[PrefSection] {
    let admin=accounts.contains{$0.me && $0.admin}
    func add() {
        showPrompt("Add User","Choose a short name for a standard account. Set the password in the system window after approval.","Continue","",label:"Account name"){name in
            guard (1...32).contains(name.utf8.count),let first=name.utf8.first,(97...122).contains(first),
                  name.utf8.allSatisfy({(97...122).contains($0) || (48...57).contains($0) || $0==45 || $0==95}) else {
                return "Start with a lowercase letter. Use a–z, numbers, - or _."
            }
            if accounts.contains(where:{$0.name==name}) {return "That account name is in use."}
            editUser(token,"add","0",name)
            return nil
        }
    }
    let tools:PrefRow={r in
        let w=admin ? 207:103
        let note=status.isEmpty ? (admin ? "Local accounts":"Only administrators can add users."):status
        gpu.controlLabel(gpu.fitted(note,r.w-w-18,13),r,13,status.isEmpty ? ink:muted,x:r.x+13,face:.regular)
        smallButton(r.child(r.w-w,9,84,27),"Refresh",enabled:!busy,refresh)
        if admin {smallButton(r.child(r.w-115,9,102,27),"Add User…",enabled:!busy,primary:!viewingMyAccount,add)}
    }
    var sections:[PrefSection]=[("",[tools])]
    if accounts.isEmpty {return sections}
    let people:[PrefRow]=accounts.map{person in
        {r in
            let active=selectedUID==person.uid
            let over=button(r){selectedUID=person.uid}
            if active || over {gpu.rect(r.inset(2),active ? tint:ink,6,active ? 0.13:0.05)}
            if person.me {drawProfile(Box(r.x+12,r.cy-15,30,30))}
            else {
                gpu.rect(Box(r.x+12,r.cy-15,30,30),active ? tint:muted,15)
                gpu.text(String(person.full.prefix(1)).uppercased(),r.x+27,r.cy,14,0xffffff,true,center:true)
            }
            let name=person.label+(person.me ? "  (You)":"")
            gpu.text(gpu.fitted(name,r.w-211,14),r.x+54,r.cy,14,ink,active)
            trailing(person.role,r.right-40,r.cy,125)
            if active {symbol("check",r.right-20,r.cy,15,tint)}
        }
    }
    guard let person=accounts.first(where:{$0.uid==selectedUID}) else {return sections}
    let last=person.admin && !accounts.contains{$0.admin && $0.uid != person.uid}
    func perform(_ operation:String,_ value:String="") {editUser(token,operation,person.uid,value)}
    var detail=[PrefRow]()
    if person.me {detail.append(profileRow)}
    if admin {
        detail.append(prefAction(person.full,"Edit Name…",enabled:!busy){
            showPrompt("Display name for "+person.name,"The sign-in name and home folder stay the same.","Save",person.full){name in
                guard !name.isEmpty,name.utf8.count<=128,!name.contains(","),!name.contains(":"),!name.hasPrefix("-"),
                      name.allSatisfy({!$0.isNewline && !$0.isWhitespace || $0==" "}) else {return "Enter a name without commas or colons."}
                if name != person.full {perform("full",name)}
                return nil
            }
        })
        if last || person.primary {
            detail.append(readout("Account type",last ? "Administrator · last admin":"Administrator · primary group"))
        } else if !busy {
            detail.append(segmented("Account type",["Standard","Admin"],person.admin ? 1:0){index in
                guard (index==1) != person.admin else {return}
                let next=index==1 ? "administrator":"standard user"
                ask("Make "+person.name+(index==1 ? " an ":" a ")+next+"?",index==1 ? "Administrators can manage other accounts and approve system changes.":"Another active administrator must remain. Sign out and back in for the new role.",["Change Role","Cancel"],destroys:true){answer,_ in
                    if answer==0 {perform("role",index==1 ? "admin":"standard")}
                }
            })
        }
    }
    if admin || person.me {
        detail.append({r in
            gpu.text("Login shell",r.x+13,r.cy,14,ink)
            let hit=r.child(r.w-218,9,204,27)
            smallButton(hit,gpu.fitted(person.shell,160,13),menu:.down,enabled:!busy && !loginShells.isEmpty){
                titlePopup(hit,loginShells.map{path in
                    MenuItem(path,checked:path==person.shell){
                        if path==person.shell {return}
                        ask("Change login shell for "+person.name+"?",path+" will be used for new login shells. Existing terminals stay open.",["Change Shell","Cancel"]){answer,_ in
                            if answer==0 {perform("shell",path)}
                        }
                    }
                })
            }
        })
        detail.append(prefAction("Password",person.me ? "Change Password…":"Set Password…",enabled:!busy){
            ask("Password for "+person.name,"Enter the new password in the system password window. Typed characters stay hidden.",["Continue","Cancel"]){answer,_ in
                if answer==0 {perform("password")}
            }
        })
    } else {
        detail.append(readout("Account type",person.role))
        detail.append(readout("Login shell",person.shell))
    }
    if person.me {detail.append(readout("Login Items",""){settingsPage("login")})}
    if admin && !person.me && !last && !person.primary {
        detail.append({r in
            gpu.text("Keep home folder and files",r.x+13,r.cy,13,muted)
            let hit=r.child(r.w-137,9,124,27)
            gpu.rect(hit,busy ? muted:0xd62d29,6)
            gpu.controlLabel("Remove User…",hit,13,0xffffff,face:.regular)
            if !busy {button(hit){
                ask("Remove "+person.name+"?","This permanently removes the account. Its home folder remains on disk. Sign the user out first.",["Remove User","Cancel"],destroys:true){answer,_ in
                    if answer==0 {perform("remove")}
                }
            }}
        })
    }
    sections.append((person.me ? "My Account":"Account · "+person.name,detail))
    sections.append(("Users",people))
    return sections
}
