import PacificNativeKit

// Removing an app from Finder, the Applications grid or by dropping it on the Trash. The host decides what may go and how
// (app_management.py, own_apps.napp). Here it is only asked, and the person confirms what it answers.

private var removal=""
/// Apps that come with the desktop, and Hybrid's counterparts of them, always stay.
func canRemoveApp(_ id:String)->Bool {isWindowsApp(id) || (isException(id) && !id.hasPrefix("hybrid-"))}
/// An own app goes to the Trash. A package can't be put back from there, so it isn't called that.
func removalItem(_ id:String)->MenuItem? {
    guard canRemoveApp(id) else {return nil}
    return MenuItem(isWindowsApp(id) || isOwnApp(id) ? "Move to Trash":"Uninstall…","⌘⌫"){settleLayer();removeApp(id)}
}
private func quotedApp(_ id:String)->String {"“"+gpu.fitted(app(id).name,220,13,face:.bold)+"”"}
func removeApp(_ id:String) {
    guard canRemoveApp(id) else {complain(quotedApp(id)+" can’t be removed because it’s part of Nautica OS.");return}
    if isWindowsApp(id) {removeWindowsApp(id);return}
    guard requestAppChange("inspectPackage",id) else {complain("Another app request is under way. Try again in a moment.");return}
    removal=id
}
/// True when this answer belongs to a removal from Finder and not to the page in Settings.
func removalAnswered(_ status:String,_ data:[[String]])->Bool {
    guard !removal.isEmpty else {return false}
    let id=removal
    if status=="refresh" {return false}
    removal=""
    switch status {
    case "trashed":hear(.trash);message="Moved to the Trash of your Linux account. Personal files were kept."
    case "managed":hear(.trash);message="Uninstalled. Personal files were kept."
    case "reviewFailed":complain(quotedApp(id)+" wasn’t removed. It changed or is still open.")
    case "review" where data.first?.count==2 && data[0][1]==id:
        func value(_ key:String)->String? {data.first{$0.count==3 && $0[0]=="detail" && $0[1]==key}?[2]}
        if let result=value("Result") {complain(result);return true}
        guard let row=data.first(where:{$0.count==4 && ($0[0]=="trash" || ($0[0]=="operation" && $0[2]=="Uninstall…"))}) else {
            let why=value("Uninstall") ?? ""
            complain(quotedApp(id)+" can’t be removed. "+(why.hasPrefix("Quit") ? "Quit it first.":why.hasPrefix("Required by") ? why+".":"The system needs it or manages it."))
            return true
        }
        let trash=row[0]=="trash"
        // The title already asks the first sentence, unless it also names a copy.
        let detail=trash && !row[3].contains("Native copy") ? row[3].split(separator:"?",maxSplits:1).last.map{String($0.drop{$0==" "})} ?? row[3]:row[3]
        ask((trash ? "Move ":"Uninstall ")+quotedApp(id)+(trash ? " to the Trash?":"?"),detail,icon:app(id).icon,
            [trash ? "Move to Trash":"Uninstall","Cancel"],destroys:true){answer,_ in
            guard answer==0 else {return}
            if requestAppChange("applyPackage",row[1]) {removal=id}
            else {complain("Another app request is under way. Try again in a moment.")}
        }
    default:return false
    }
    return true
}
func forgetRemoval() {removal=""}
