import FoundationEssentials

struct FixProposal:Decodable {
    struct Element:Decodable {
        let kind,text:String
        let x,y,w,h:Int
        var valid:Bool {
            ["card","title","label","detail","button","primary","line","bar"].contains(kind) &&
            (0..<1000).contains(x) && (0..<1000).contains(y) &&
            (1...1000-x).contains(w) && (1...1000-y).contains(h) && text.utf8.count<=200
        }
    }
    let answer,difficulty:String
    let low,high:Int
    let elements:[Element]
    static func parse(_ input:String)->Self? {
        guard input.utf8.count<=24000,let plan=try? JSONDecoder().decode(Self.self,from:Data(input.utf8)),
              (1...4000).contains(plan.answer.utf8.count),["Easy","Moderate","Hard"].contains(plan.difficulty),
              (1...100800).contains(plan.low),(plan.low...100800).contains(plan.high),
              plan.elements.count<=32,plan.elements.allSatisfy({$0.valid}),
              plan.elements.filter({$0.kind=="primary"}).count<=1 else {return nil}
        return plan
    }
    var estimate:String {
        let hours=low>=60 && low%60==0 && high%60==0
        let unit=hours ? 60:1
        return difficulty+"   ·   "+String(low/unit)+(high==low ? "":"–"+String(high/unit))+(hours ? " hr":" min")
    }
}

struct FixTurn:Encodable {
    let request,answer:String
}

struct FixPrompt:Encodable {
    let scope,selection,request:String
    var history=[FixTurn]()
    func packet(_ turns:[FixTurn])->String? {
        var prompt=self
        // Budget for the second layer of JSON quoting and the assistant envelope.
        func encode()->String? {
            guard let data=try? JSONEncoder().encode(prompt),data.count<=3300,
                  let escaped=try? JSONEncoder().encode(String(decoding:data,as:UTF8.self)),escaped.count<3700 else {return nil}
            return String(decoding:data,as:UTF8.self)
        }
        var last=encode()
        for turn in turns.suffix(6).reversed() {
            prompt.history.insert(turn,at:0)
            guard let next=encode() else {break}
            last=next
        }
        return last
    }
}
