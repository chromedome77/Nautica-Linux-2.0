/// Classify the parsed plot. Coefficients, translations and min/max clipping preserve its family.
private extension Formula {
    var family:String {
        typealias Term=(degree:Double,value:Double?,kind:String?)
        var stack=[Term]()
        for op in code {
            switch op {
            case .number(let n):stack.append((0,n,nil))
            case .variable:stack.append((1,nil,nil))
            case .neg:
                let a=stack.removeLast();stack.append((a.degree,a.value.map{-$0},a.kind))
            case .call(let f):
                let a=stack.removeLast()
                if let v=a.value {stack.append((0,f(v),nil));continue}
                let name:String
                switch f {
                case .sin,.cos,.tan,.sec,.csc,.cot,.asin,.acos,.atan,.sind,.cosd,.tand,.asind,.acosd,.atand:name="Trigonometric"
                case .sinh,.cosh,.tanh,.asinh,.acosh,.atanh:name="Hyperbolic"
                case .exp:name="Exponential"
                case .ln,.log,.log2:name="Logarithmic"
                case .sqrt,.cbrt:name="Radical"
                case .abs:name="Absolute value"
                default:name=f.rawValue
                }
                stack.append((a.degree,nil,name))
            default:
                let b=stack.removeLast(),a=stack.removeLast()
                var t:Term=(max(a.degree,b.degree),nil,a.kind ?? b.kind)
                switch op {
                case .mul:t.degree=a.degree+b.degree
                case .div:if b.degree>0 {t.kind="Rational"}
                case .pow:
                    if let v=b.value,v>=0,v.rounded()==v {t.degree=a.degree*v}
                    else {t.kind=b.degree>0 ? "Exponential":"Power"}
                case .call2(let f):
                    if f == .atan2 {t.kind="Trigonometric"}
                    if f == .logb {t.kind="Logarithmic"}
                    if f == .root || f == .nthRoot {t.kind="Radical"}
                    if f == .mod {t.kind="Periodic"}
                default:break
                }
                stack.append(t)
            }
        }
        guard let a=stack.last else {return "Expression"}
        if let k=a.kind {return k}
        switch a.degree {
        case 0:return "Constant"
        case 1:return "Linear"
        case 2:return "Quadratic"
        case 3:return "Cubic"
        default:return "Polynomial"
        }
    }
}

extension Plot {
    public static func family(_ rows:[String])->String {
        var names=[String]()
        for case .success(let plot) in read(rows) {
            let name:String
            switch plot.kind {
            case .number:continue
            case .function(let f):name=f.family
            case .sideways(let f):name=f.family+" in y"
            case .surface(let f):name=f.family+" surface"
            case .implicit(let f):name=f.family+" relation"
            case .solid(let f):name=f.family+" solid"
            case .polar(let f):name=f.family+" polar"
            case .curve:name="Parametric curve"
            case .wire:name="Space curve"
            }
            if !names.contains(name) {names.append(name)}
        }
        return names.isEmpty ? "Calculation":names.sorted().joined(separator:" + ")
    }
}

public struct FormulaChange {
    public enum Mark {case unchanged,value,notation}
    public let text:String
    public let marks:[Mark]
    public init(_ text:String,from old:String?) {
        self.text=text
        var marks=[Mark](repeating:.unchanged,count:text.count)
        if let old,old != text {
            let tokens=Self.tokens(text)
            for case .insert(let index,_,_) in tokens.map(\.word).difference(from:Self.tokens(old).map(\.word)) {
                let token=tokens[index]
                for i in token.range {marks[i]=token.value ? .value:.notation}
            }
        }
        self.marks=marks
    }
    private static func tokens(_ text:String)->[(word:String,range:Range<Int>,value:Bool)] {
        let c=Array(text)
        var i=0,out=[(String,Range<Int>,Bool)]()
        func digit(_ j:Int)->Bool {j<c.count && c[j].isASCII && c[j].isNumber}
        while i<c.count {
            if c[i].isWhitespace {i+=1;continue}
            let start=i,value=digit(i) || c[i]=="."
            if value {
                while digit(i) || (i<c.count && c[i]==".") {i+=1}
                if i<c.count && (c[i]=="e" || c[i]=="E") {
                    var end=i+1
                    if end<c.count && (c[end]=="-" || c[end]=="+") {end+=1}
                    if digit(end) {i=end;while digit(i) {i+=1}}
                }
            } else if c[i].isLetter {
                i+=1
                var end=i
                while end<c.count && end-start<8 && (c[end].isLetter || digit(end)) {
                    end+=1
                    let name=String(c[start..<end]).lowercased()
                    if Formula.names[name] != nil || Formula.constants[name] != nil || name=="theta" {i=end}
                }
            } else {i+=1}
            out.append((String(c[start..<i]),start..<i,value))
        }
        return out
    }
}

/// Session history is separate from saved calculator inputs and the provider's context.
public struct MathTape {
    public struct Entry {
        public let id:Int,family:String,question:String,reply:String,formulas:[FormulaChange]
        public fileprivate(set) var sources=[MathTutor.Source]()
        public fileprivate(set) var search=""
        public var rows:[String] {formulas.map(\.text)}
    }
    public private(set) var entries=[Entry]()
    private var serial=0
    public init() {}
    public mutating func searched(_ id:Int,sources:[MathTutor.Source]=[],status:String) {
        guard let i=entries.firstIndex(where:{$0.id==id}) else {return}
        entries[i].sources=sources;entries[i].search=status
    }
    public mutating func record(_ question:String,_ reply:String,before:[String]=[],after:[String]=[],topic:String="Calculation") {
        let last=entries.last{!$0.formulas.isEmpty}
        let changed=before != after && !after.isEmpty
        let title=after.isEmpty ? topic:Plot.family(after)
        if changed,before.contains(where:{!$0.isEmpty}),before != last?.rows {
            append("","",Plot.family(before),before,[])
        }
        append(question,reply,title,changed ? after:[],before)
        if entries.count>60 {entries.removeFirst(entries.count-60)}
    }
    private mutating func append(_ q:String,_ r:String,_ name:String,_ rows:[String],_ old:[String]) {
        serial+=1
        let initial=old.allSatisfy{$0.isEmpty}
        var unused=Array(old.indices)
        let matches=rows.map { row -> Int? in
            guard let i=unused.firstIndex(where:{old[$0]==row}) else {return nil}
            return unused.remove(at:i)
        }
        let formulas=rows.enumerated().map { i,row -> FormulaChange in
            let previous=matches[i] ?? (unused.isEmpty ? nil:unused.removeFirst())
            return FormulaChange(row,from:initial ? nil:previous.map{old[$0]} ?? "")
        }
        entries.append(Entry(id:serial,family:name,question:q,reply:r,formulas:formulas))
    }
}
