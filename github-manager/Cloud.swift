import Foundation

struct CloudRepository:Codable {
    let id:Int64,full_name,description,visibility:String
    let admin,archived,fork:Bool
    static let bridge="/usr/lib/pacific-native/github_repos.py"
    static var available:Bool {FileManager.default.isReadableFile(atPath:bridge)}
    var url:String {"https://github.com/"+full_name}
    var editable:Bool {admin && !archived && !fork}
    var summary:String {
        [admin ? "Admin":"No admin access",archived ? "Archived":"",fork ? "Fork":"",description]
            .filter{!$0.isEmpty}.joined(separator:" · ")
    }
    func permits(_ action:String)->Bool {
        switch action {
        case "download":return true
        case "delete":return admin
        case "public","private":return editable && visibility != action
        default:return false
        }
    }
    static func decode(_ data:Data)throws->[Row] {
        try JSONDecoder().decode([CloudRepository].self,from:data).map {
            guard $0.id>0,$0.full_name.range(of:"^[A-Za-z0-9][A-Za-z0-9_-]{0,99}/(?!\\.{1,2}\\z)[A-Za-z0-9_.-]{1,100}\\z",options:.regularExpression) != nil else {
                throw Failure(text:"Invalid GitHub repository data. Sync again.")
            }
            return Row($0.full_name,$0.summary,$0.visibility.uppercased(),$0.url,cloud:$0)
        }
    }
    static func all()throws->[Row] {
        if available {
            let result=try Repository.empty.run("python3",["-IB",bridge],input:Data(#"{"action":"list"}"#.utf8))
            return try decode(Data(result.utf8))
        }
        let fields = #".[] | {id,full_name,visibility,archived,fork,admin:(.permissions.admin==true),description:((.description//"")[:160])} | @json"#
        let result=try Repository.empty.run("gh",["api","--hostname","github.com","user/repos?per_page=100&sort=full_name&direction=asc","--paginate","--jq",fields])
        return try decode(Data(("["+result.split(separator:"\n").joined(separator:",")+"]").utf8))
    }
    func apply(_ action:String,_ typed:String)throws->String {
        guard Self.available,permits(action),action=="download" || typed==full_name else {throw Failure(text:"Review the repository and action again.")}
        struct Request:Encodable {let action,typed:String;let row:CloudRepository}
        let input=try JSONEncoder().encode(Request(action:action,typed:typed,row:self))
        let result=try Repository.empty.run("python3",["-IB",Self.bridge],input:input)
        return try JSONDecoder().decode(String.self,from:Data(result.utf8))
    }
}
