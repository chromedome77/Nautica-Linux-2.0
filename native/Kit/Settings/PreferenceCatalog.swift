import FoundationEssentials

public struct PreferenceField:Decodable,Sendable {
    public let key,title:String
    public let note:String?
    public let value:PropertyValue
    private let options:[PropertyValue]?,labels:[String]?
    public var choices:[PropertyValue] {options ?? [.boolean(false),.boolean(true)]}
    public var names:[String] {labels ?? choices.map(Self.text)}
    public static func text(_ property:PropertyValue)->String {
        switch property {
        case .boolean(let b):return b ? "1":"0"
        case .integer(let n):return String(n)
        case .string(let s):return s
        default:return ""
        }
    }
    public func parse(_ text:String)->PropertyValue? {choices.first{Self.text($0)==text}}
    public func label(_ property:PropertyValue)->String {
        if case .boolean(let b)=property {return b ? "On":"Off"}
        return choices.firstIndex(of:property).map{names[$0]} ?? "Invalid"
    }
}

public struct PreferenceCatalog:Sendable {
    public typealias Values=PacificPreferences.Values
    public let sections:[String:[PreferenceField]],owners:[String:String],fields:[String:PreferenceField]
    public init(_ data:Data)throws {
        let file=try PropertyListDecoder().decode([String:[PreferenceField]].self,from:data)
        var sections=[String:[PreferenceField]](),owners=[String:String](),fields=[String:PreferenceField]()
        for (name,rows) in file {
            let domain="org.pacific."+name
            guard PacificPreferences.domains.contains(domain),!rows.isEmpty else {throw PreferenceError.invalidDomain}
            for field in rows {
                let choices=field.choices,keys=choices.map(PreferenceField.text)
                guard fields[field.key]==nil,choices.contains(field.value),(2...6).contains(choices.count),
                      choices.count==field.names.count,!keys.contains(""),Set(keys).count==choices.count else {throw PreferenceError.invalidValue}
                fields[field.key]=field;owners[field.key]=domain
            }
            sections[domain]=rows
        }
        guard sections.count==PacificPreferences.domains.count else {throw PreferenceError.invalidDomain}
        self.sections=sections;self.owners=owners;self.fields=fields
    }
    public func seed(_ db:PacificPreferences,_ domain:String,inheriting:Set<String>)throws {
        guard let rows=sections[domain] else {throw PreferenceError.invalidDomain}
        try db.update(domain,create:true){values in
            for field in rows where values[field.key]==nil && !inheriting.contains(field.key) {
                values[field.key]=field.value
            }
        }
    }
    public func commit(_ db:PacificPreferences,_ name:String,_ changes:Values,expecting old:Values)throws {
        guard !changes.isEmpty,sections[name] != nil else {throw PreferenceError.invalidDomain}
        try db.update(name){stored in
            for (key,value) in changes {
                guard owners[key]==name,fields[key]?.choices.contains(value)==true else {throw PreferenceError.invalidValue}
                guard stored[key]==old[key] else {throw PreferenceError.conflict}
                stored[key]=value
            }
        }
    }
}
