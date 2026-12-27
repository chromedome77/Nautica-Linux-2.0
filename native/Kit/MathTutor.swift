import FoundationEssentials

/// Shared by Graph, Tape and Study. A model can classify a request but never sets the counter.
public struct MathTutor {
    public enum Status:String,Decodable {case math,clarify,unrelated}
    public struct Reply:Decodable {
        public let status:Status,note:String?,formulas:[String]?,x:[Double]?
        public let lesson:String?,inputs:[String]?
        public init(_ status:Status,_ note:String?=nil,formulas:[String]?=nil,lesson:String?=nil,inputs:[String]?=nil) {
            self.status=status;self.note=note;self.formulas=formulas;x=nil;self.lesson=lesson;self.inputs=inputs
        }
        public static func read(_ text:String)->Reply? {
            guard let i=text.firstIndex(of:"{"),let j=text.lastIndex(of:"}"),i<j,
                  let r=try? JSONDecoder().decode(Reply.self,from:Data(text[i...j].utf8)) else {return nil}
            guard r.status != .math || r.note?.contains(where:{!$0.isWhitespace})==true || r.formulas?.isEmpty==false else {return nil}
            return r
        }
    }
    public init() {}
    private var misses=0
    public var paused:Bool {misses>=3}
    public static let clarify="What quantity or equation do you want to work out? Please include the known values and what you need to find."
    public mutating func receive(_ reply:Reply)->String {
        switch reply.status {
        case .unrelated:
            misses=min(3,misses+1)
            return paused ? "":misses==1 ? "Let’s stay focused on math. What problem are you working on?":"Please ask a math question. One more unrelated request will pause replies until you return to math."
        case .clarify:
            return paused ? "":(reply.note?.contains(where:{!$0.isWhitespace})==true ? String(reply.note!.prefix(300)):Self.clarify)
        case .math:
            misses=0
            return String((reply.note ?? "").prefix(1200))
        }
    }
    /// Common cases work offline. The model handles domain-specific questions and unfamiliar vocabulary.
    public func local(_ text:String,graph:Bool,degrees:Bool)->Reply? {
        let words=text.lowercased().split{!$0.isLetter && !$0.isNumber}.map(String.init)
        let phrase=words.joined(separator:" ")
        var expression=text
        for prefix in ["what is ","calculate ","evaluate "] where text.lowercased().hasPrefix(prefix) {
            expression=String(text.dropFirst(prefix.count))
        }
        if expression.last=="?" {expression.removeLast()}
        if let f=try? Formula(expression,degrees:!graph && degrees),f.isConstant {
            let v=f()
            return Reply(.math,v.isFinite ? "\(expression) = \(Formula.text(v))":"This has no finite value. Check the function’s domain and any denominators.")
        }
        if graph,text.utf8.count<=300,text.contains("="),case .success(let plot)=Plot.read([text])[0],plot.dimension>0 {
            return Reply(.math,"Plotted "+text,formulas:[text])
        }
        if words.isEmpty || ["help","what","i m confused","can you help","i don t understand","solve","calculate","plot","graph","solve for x","explain math"].contains(phrase) {
            return Reply(.clarify)
        }
        let mathSymbols=text.contains{"=+×÷^∫√π∑".contains($0)}
        let subjects:Set<String>=["math","maths","mathematics","calculate","solve","plot","graph","average","mean","statistics","probability","odds","chance","correlation","rate","estimate","model","slope","equation","physics","integral","derivative","ratio","distribution","velocity","speed","percent","algebra","distance","linear","regression","calculus","matrix","variance","data"]
        if !mathSymbols,subjects.isDisjoint(with:words),!text.contains(where:\.isNumber),
           ["hello","hi","hey","how are you","who are you","what is your name"].contains(phrase) ||
           !Set(["weather","joke","jokes","poem","story","movie","movies","song","songs","recipe","football","gossip","news","pizza","lyrics","president","horoscope"]).isDisjoint(with:words) {
            return Reply(.unrelated)
        }
        return nil
    }
}

extension MathTutor {
    public struct Source:Decodable {
        public let title,example,url:String
        public static func read(_ text:String)->[Source] {
            guard let start=text.firstIndex(of:"["),let end=text.lastIndex(of:"]"),start<end,
                  let sources=try? JSONDecoder().decode([Source].self,from:Data(text[start...end].utf8)) else {return []}
            var seen=Set<String>()
            return Array(sources.filter { s in
                guard (1...100).contains(s.title.count),(1...360).contains(s.example.count),
                      s.url.hasPrefix("https://"),s.url.utf8.count<=1800,
                      !s.url.contains(where:{$0.isWhitespace || !$0.isASCII || $0.asciiValue!<33 || $0=="\\"}),
                      let host=s.url.dropFirst(8).split(separator:"/",omittingEmptySubsequences:false).first,
                      host.split(separator:".").count>=2,host.allSatisfy({$0.isLetter || $0.isNumber || $0=="." || $0=="-"}) else {return false}
                return seen.insert(s.url).inserted
            }.prefix(2))
        }
    }
}
