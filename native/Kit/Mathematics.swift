import Glibc

public struct FormulaError:Error {public let text:String;init(_ t:String) {text=t}}

/// A formula, read once into code for a small stack machine. No interpreter, no process, no names it doesn't know.
public struct Formula {
    enum Op:Equatable {case number(Double),variable(Int),add,sub,mul,div,pow,neg,plusPart,minusPart,call(Function),call2(Function)}
    enum Function:String,CaseIterable {
        case sin,cos,tan,asin,acos,atan,sind,cosd,tand,asind,acosd,atand,sinh,cosh,tanh,asinh,acosh,atanh,ln,log,log2,exp,sqrt,cbrt,abs,sign,floor,ceil,round,fact,sec,csc,cot,min,max,mod,root,nthRoot,logb,atan2
        var pair:Bool {[.min,.max,.mod,.root,.nthRoot,.logb,.atan2].contains(self)}
        var inDegrees:Function? {[.sin:.sind,.cos:.cosd,.tan:.tand,.asin:.asind,.acos:.acosd,.atan:.atand][self]}
        var inverse:Function? {[.sin:.asin,.cos:.acos,.tan:.atan,.sinh:.asinh,.cosh:.acosh,.tanh:.atanh][self]}
        func callAsFunction(_ x:Double)->Double {
            // What is 0 on paper is 0 here: sin(π) is 1.2e-16 in the processor. tan has no value where cos is 0.
            func snap(_ v:Double)->Double {Swift.abs(v)<1e-15 && Swift.abs(x)>1 ? 0:v}
            switch self {
            case .sin:return snap(Glibc.sin(x))
            case .cos:return snap(Glibc.cos(x))
            case .tan:let c=Function.cos(x);return c==0 ? .nan:Function.sin(x)/c
            case .sec:return 1/Function.cos(x)
            case .csc:return 1/Function.sin(x)
            case .cot:return Function.cos(x)/Function.sin(x)
            case .sind:
                let r=fmod(x,360),k=r/30
                if k==k.rounded(),let v=[0:0,1:0.5,3:1,5:0.5,6:0,7:-0.5,9:-1,11:-0.5][(Int(k)+12)%12] as Double? {return v}
                return Glibc.sin(r * .pi/180)
            case .cosd:return Function.sind(fmod(x,360)+90)
            case .tand:let c=Function.cosd(x);return c==0 ? .nan:fmod(x,45)==0 && fmod(x,90) != 0 ? (fmod(fmod(x,180)+180,180)==45 ? 1:-1):Function.sind(x)/c
            case .asin:return Glibc.asin(x)
            case .acos:return Glibc.acos(x)
            case .atan:return Glibc.atan(x)
            case .asind:return Glibc.asin(x)*180 / .pi
            case .acosd:return Glibc.acos(x)*180 / .pi
            case .atand:return Glibc.atan(x)*180 / .pi
            case .sinh:return Glibc.sinh(x)
            case .cosh:return Glibc.cosh(x)
            case .tanh:return Glibc.tanh(x)
            case .asinh:return Glibc.asinh(x)
            case .acosh:return Glibc.acosh(x)
            case .atanh:return Glibc.atanh(x)
            case .ln:return Glibc.log(x)
            case .log:return Glibc.log10(x)
            case .log2:return Glibc.log2(x)
            case .exp:return Glibc.exp(x)
            case .sqrt:return x.squareRoot()
            case .cbrt:return Glibc.cbrt(x)
            case .abs:return Swift.abs(x)
            case .sign:return x>0 ? 1:x<0 ? -1:x
            case .floor:return x.rounded(.down)
            case .ceil:return x.rounded(.up)
            case .round:return x.rounded()
            case .fact:
                if x<0 && x==x.rounded() {return .nan}
                if x==x.rounded() && x<=170 {return x<2 ? 1:(2...Int(x)).reduce(1){$0*Double($1)}}
                return tgamma(x+1)
            default:return .nan
            }
        }
        func callAsFunction(_ a:Double,_ b:Double)->Double {
            switch self {
            case .min:return Swift.min(a,b)
            case .max:return Swift.max(a,b)
            case .mod:return a-b*(a/b).rounded(.down)
            case .root:return Formula.power(b,1/a,odd:a)
            case .nthRoot:return Formula.power(a,1/b,odd:b)
            case .logb:return Glibc.log(a)/Glibc.log(b)
            case .atan2:return Glibc.atan2(a,b)
            default:return .nan
            }
        }
    }
    /// An odd root of a negative number is real: (-8)^(1/3) is -2.
    static func power(_ a:Double,_ b:Double,odd given:Double?=nil)->Double {
        if a<0 && b != b.rounded() {
            let n=given ?? 1/b
            if Swift.abs(n-n.rounded())<1e-9,Swift.abs(n)<1000,Int(n.rounded())%2 != 0 {return -Glibc.pow(-a,b)}
        }
        return Glibc.pow(a,b)
    }
    public static let variables=["x","y","z","t","θ"]
    private static let names:[String:Function] = {
        var all=[String:Function]()
        for f in Function.allCases where !["fact","root","nthRoot","logb","sind","cosd","tand","asind","acosd","atand"].contains(f.rawValue) {all[f.rawValue]=f}
        for (a,b) in [("arcsin",Function.asin),("arccos",.acos),("arctan",.atan),("sgn",.sign),("lg",.log),("ld",.log2),("log10",.log),("root",.root)] {all[a]=b}
        return all
    }()
    public static let constants=["pi":Double.pi,"π":Double.pi,"e":M_E,"tau":2*Double.pi,"τ":2*Double.pi,"phi":(1+5.0.squareRoot())/2,"φ":(1+5.0.squareRoot())/2]
    private(set) var code=[Op]()
    private var depth=1
    public func uses(_ v:Int)->Bool {code.contains(.variable(v))}
    public var isConstant:Bool {!code.contains{if case .variable=$0 {return true};return false}}

    /// `known` are the person's own numbers, such as a = 2.
    public init(_ text:String,known:[String:Double]=[:],degrees:Bool=false) throws {
        guard text.utf8.count<=600 else {throw FormulaError("This formula is too long.")}
        var p=Parser(text,known,degrees)
        try p.sum()
        if let c=p.peek {throw FormulaError(c==")" ? "One “)” too many.":"“\(c)” doesn’t fit here.")}
        code=p.code
        var now=0
        for op in code {
            switch op {
            case .number,.variable:now+=1
            case .neg,.call:break
            default:now-=1
            }
            depth=max(depth,now)
        }
    }
    static func minus(_ a:Formula,_ b:Formula)->Formula {
        var f=a;f.code+=b.code+[.sub];f.depth=max(a.depth,1+b.depth);return f
    }
    public func callAsFunction(_ x:Double=0,_ y:Double=0,_ z:Double=0,t:Double=0,theta:Double=0)->Double {
        withUnsafeTemporaryAllocation(of:Double.self,capacity:depth) { s in
            var n=0
            for op in code {
                switch op {
                case .number(let v):s[n]=v;n+=1
                case .variable(let i):s[n]=i==0 ? x:i==1 ? y:i==2 ? z:i==3 ? t:theta;n+=1
                case .neg:s[n-1] = -s[n-1]
                case .call(let f):s[n-1]=f(s[n-1])
                default:
                    n-=1
                    let a=s[n-1],b=s[n]
                    switch op {
                    case .add:s[n-1]=a+b
                    case .sub:s[n-1]=a-b
                    case .mul:s[n-1]=a*b
                    case .div:s[n-1]=a/b
                    case .pow:s[n-1]=Self.power(a,b)
                    case .plusPart:s[n-1]=a+a*b
                    case .minusPart:s[n-1]=a-a*b
                    case .call2(let f):s[n-1]=f(a,b)
                    default:break
                    }
                }
            }
            return s[0]
        }
    }

    private struct Parser {
        let input:[Character],known:[String:Double],degrees:Bool
        var at=0,code=[Op](),level=0,bars=0,lonePart=false
        static let raised:[Character:Character]=["⁰":"0","¹":"1","²":"2","³":"3","⁴":"4","⁵":"5","⁶":"6","⁷":"7","⁸":"8","⁹":"9","⁻":"-"]
        init(_ text:String,_ known:[String:Double],_ degrees:Bool) {
            let same:[Character:Character]=["×":"*","·":"*","⋅":"*","÷":"/","∕":"/","−":"-","–":"-","[":"(","]":")","{":"(","}":")"]
            var clean=[Character]()
            for c in text {
                if c=="*" && clean.last=="*" {clean[clean.count-1]="^"} else {clean.append(same[c] ?? c)}
            }
            input=clean;self.known=known;self.degrees=degrees
        }
        var peek:Character? {
            mutating get {
                while at<input.count && input[at].isWhitespace {at+=1}
                return at<input.count ? input[at]:nil
            }
        }
        mutating func take(_ c:Character)->Bool {
            guard peek==c else {return false}
            at+=1;return true
        }
        mutating func sum() throws {
            level+=1;defer {level-=1}
            guard level<60 else {throw FormulaError("Too many brackets.")}
            try product()
            while true {
                let plus=take("+")
                guard plus || take("-") else {return}
                try product()
                // 200 + 10% is 220, as on a pocket calculator.
                code.append(lonePart ? (plus ? .plusPart:.minusPart):plus ? .add:.sub)
            }
        }
        mutating func begins()->Bool {
            guard let c=peek else {return false}
            return c.isNumber && Parser.raised[c]==nil || c=="." || c=="(" || c=="√" || c=="∛" || (c.isLetter && c != "ʸ") || (c=="|" && bars==0)
        }
        mutating func product() throws {
            try sign()
            while true {
                if take("*") {try sign();code.append(.mul)}
                else if take("/") {try sign();code.append(.div)}
                else if begins() {try raisedValue();code.append(.mul)}
                else {return}
                lonePart=false
            }
        }
        mutating func sign() throws {
            level+=1;defer {level-=1}
            guard level<200 else {throw FormulaError("Too many signs.")}
            if take("-") {try sign();code.append(.neg);lonePart=false}
            else if take("+") {try sign()}
            else {try raisedValue()}
        }
        mutating func raisedValue() throws {
            lonePart=false
            try value()
            while let c=peek {
                if c=="!" {at+=1;code.append(.call(.fact))}
                else if c=="%" {at+=1;code+=[.number(100),.div];lonePart=true;continue}
                else if let n=small() {code+=[.number(n),.pow]}
                else {break}
                lonePart=false
            }
            if take("^") {try sign();code.append(.pow);lonePart=false}
            else if take("ʸ") {guard take("√") else {throw FormulaError("Something is missing after “ʸ”.")};try sign();code.append(.call2(.nthRoot));lonePart=false}
        }
        mutating func small()->Double? {
            guard let c=peek,Parser.raised[c] != nil else {return nil}
            var digits=""
            while at<input.count,let d=Parser.raised[input[at]] {digits.append(d);at+=1}
            return Double(digits)
        }
        mutating func close() throws {
            // Brackets left open at the end close by themselves.
            if peek != nil && !take(")") {throw FormulaError("A “)” is missing.")}
        }
        mutating func value() throws {
            guard let c=peek else {throw FormulaError(at==0 ? "Enter a formula.":"Something is missing at the end.")}
            if c.isASCII && c.isNumber || c=="." {
                var text="";let from=at
                while at<input.count,input[at].isASCII && input[at].isNumber || input[at]=="." {text.append(input[at]);at+=1}
                if at<input.count,input[at]=="E" || input[at]=="e" {
                    let signed=at+1<input.count && (input[at+1]=="-" || input[at+1]=="+"),first=at+(signed ? 2:1)
                    if first<input.count,input[first].isASCII,input[first].isNumber {
                        text+="e"+(signed ? String(input[at+1]):"");at=first
                        while at<input.count,input[at].isASCII,input[at].isNumber {text.append(input[at]);at+=1}
                    }
                }
                guard let n=Double(text.hasSuffix(".") ? text+"0":text) else {throw FormulaError("“\(String(input[from..<at]))” isn’t a number.")}
                code.append(.number(n));return
            }
            if take("(") {try sum();try close();lonePart=false;return}
            if take("|") {
                bars+=1;try sum();bars-=1
                guard take("|") else {throw FormulaError("A “|” is missing.")}
                code.append(.call(.abs));lonePart=false;return
            }
            if take("√") {try raisedValue();code.append(.call(.sqrt));lonePart=false;return}
            if take("∛") {try raisedValue();code.append(.call(.cbrt));lonePart=false;return}
            guard c.isLetter,c != "ʸ" else {throw FormulaError(")+*/^=".contains(c) ? "Something is missing before “\(c)”.":"“\(c)” isn’t known here.")}
            // The longest name counts, so xsin2x is x · sin(2x), and xy is x · y.
            var end=at
            while end<input.count,input[end].isLetter || input[end].isASCII && input[end].isNumber {end+=1}
            let from=at
            for stop in stride(from:end,to:at,by:-1) {
                let name=String(input[at..<stop]),low=name.lowercased()
                if let f=Formula.names[low] {at=stop;try call(f);return}
                if let n=known[name] ?? Formula.constants[low] {at=stop;code.append(.number(n));return}
                if let v=Formula.variables.firstIndex(of:low=="theta" || low=="ϑ" ? "θ":low) {at=stop;code.append(.variable(v));return}
            }
            while end>from+1,input[end-1].isNumber {end-=1}
            throw FormulaError("“\(String(input[from..<end]))” isn’t known here.")
        }
        mutating func call(_ found:Function) throws {
            var f=found,raise:Double?
            if let n=small() {raise=n}
            else if peek=="^" {
                at+=1
                let negative=take("-");var digits=""
                while at<input.count,input[at].isASCII,input[at].isNumber {digits.append(input[at]);at+=1}
                guard let n=Double(digits) else {throw FormulaError("A number is missing after “^”.")}
                raise=negative ? -n:n
            }
            if raise == -1,let inverse=f.inverse {f=inverse;raise=nil}
            if degrees,let d=f.inDegrees {f=d}
            var count=1
            if take("(") {
                try sum()
                while take(",") || take(";") {
                    try sum();count+=1
                    if f == .min || f == .max {code.append(.call2(f))}
                }
                try close()
            } else {
                // sin 2x is sin(2x), and sin x cos x is sin(x) · cos(x).
                if take("-") {try raisedValue();code.append(.neg)} else {try raisedValue()}
                while begins(),!nextIsFunction() {try raisedValue();code.append(.mul)}
            }
            if f == .log && count==2 {code.append(.call2(.logb))}
            else if f == .min || f == .max {if count<2 {throw FormulaError("\(f.rawValue) needs two numbers, with a comma between them.")}}
            else if count != (f.pair ? 2:1) {throw FormulaError(f.pair ? "\(f.rawValue) needs two numbers, with a comma between them.":"\(found.rawValue) takes one number.")}
            else {code.append(f.pair ? .call2(f):.call(f))}
            if let n=raise {code+=[.number(n),.pow]}
            lonePart=false
        }
        mutating func nextIsFunction()->Bool {
            guard let c=peek,c.isLetter else {return false}
            var end=at
            while end<input.count,input[end].isLetter || input[end].isASCII && input[end].isNumber {end+=1}
            return stride(from:end,to:at,by:-1).contains{Formula.names[String(input[at..<$0]).lowercased()] != nil}
        }
    }

    /// The shortest text of a number with at most this many digits.
    public static func text(_ v:Double,digits:Int=12)->String {
        guard v.isFinite else {return v.isNaN ? "Undefined":v>0 ? "∞":"−∞"}
        var buffer=[CChar](repeating:0,count:64)
        _=withVaList([Int32(digits),v]){vsnprintf(&buffer,64,"%.*g",$0)}
        var s=String(cString:buffer)
        if let e=s.firstIndex(of:"e") {s=s[..<e]+"E"+String(Int(s[s.index(after:e)...]) ?? 0)}
        return s=="-0" ? "0":s
    }
}

/// The keys of the calculator. What was typed stays visible until =, and × comes before +, as on a Mac since macOS 15.
public struct Calculator {
    public struct Line:Equatable {public let sum,result:String,number:String?}
    public private(set) var entry=[String](),past="",problem="",history=[Line](),memory=0.0
    public var degrees=true
    private var fresh=false,again=[String]()
    public init() {}
    static let operators:Set<String>=["+","−","×","÷"]
    private static func isNumber(_ t:String?)->Bool {t.map{$0.last!.isASCII && $0.last!.isNumber || $0.last=="."} ?? false}
    /// How it is written: 1234.5 as 1,234.5.
    public static func shown(_ token:String)->String {
        guard isNumber(token),!token.contains("E") else {return token.replacingMinus}
        let whole=token.drop{$0=="-"}.prefix{$0 != "."},digits=Array(whole)
        var grouped=""
        for (i,c) in digits.enumerated() {
            if i>0 && (digits.count-i)%3==0 {grouped+=","}
            grouped.append(c)
        }
        return (token.hasPrefix("-") ? "−":"")+grouped+token.drop{$0=="-"}.dropFirst(whole.count)
    }
    public var display:String {!problem.isEmpty ? problem:entry.isEmpty ? "0":entry.map(Self.shown).joined()}
    /// A plain number to copy, when there is one.
    public var value:String {entry.count==1 ? entry[0]:display}
    public mutating func set(_ number:String) {entry=[number];past="";problem="";fresh=true;again=[]}
    public mutating func forget() {history=[]}
    public mutating func record(_ sum:String,_ result:String,number:Double?) {
        guard !sum.isEmpty,!result.isEmpty else {return}
        history.append(Line(sum:sum,result:result,number:number.flatMap{$0.isFinite ? Formula.text($0):nil}))
        if history.count>200 {history.removeFirst()}
    }
    public mutating func appendExpression(_ expression:String)throws {
        let f=try Formula(expression,degrees:degrees)
        guard f.isConstant else {throw FormulaError("Use numbers here. Open Graph to plot variables.")}
        let v=f()
        guard v.isFinite else {throw FormulaError("This expression has no finite result. Check its domain.")}
        record(expression,Self.shown(Formula.text(v)),number:v)
    }
    private func code(_ tokens:[String])->String {tokens.map{$0=="e" || $0.hasPrefix("-") && Self.isNumber($0) ? "("+$0+")":$0}.joined(separator:"")}
    private func evaluate(_ tokens:[String]) throws ->Double {try Formula(code(tokens),degrees:degrees)()}
    public mutating func press(_ key:String) {
        let k=["/":"÷","*":"×","-":"−","\r":"=","c":"AC"][key] ?? key
        if !problem.isEmpty {problem="";entry=[];fresh=false}
        let last=entry.last
        switch k {
        case "AC":entry=[];past="";fresh=false;again=[]
        case "⌫":
            if fresh {entry=[];fresh=false;return}
            if let t=last,Self.isNumber(t),t.count>1,t != "-0" {
                let less=String(t.dropLast());entry[entry.count-1]=less=="-" ? "-0":less
            } else {_=entry.popLast()}
        case "0"..."9" where k.count==1,".":
            if fresh {entry=[];past="";fresh=false}
            guard let t=entry.last,Self.isNumber(t) else {entry.append(k=="." ? "0.":k);return}
            if k=="." && (t.contains(".") || t.contains("E")) || t.filter({$0.isNumber}).count>=17 {return}
            entry[entry.count-1]=t=="0" && k != "." ? k:t=="-0" && k != "." ? "-"+k:t+k
        case "+","−","×","÷":
            fresh=false
            if entry.isEmpty {if k != "−" {entry=["0"]}}
            else if let t=last,Self.operators.contains(t) {entry.removeLast()}
            entry.append(k)
        case "±":
            fresh=false
            if let t=last,Self.isNumber(t) {entry[entry.count-1]=t.hasPrefix("-") ? String(t.dropFirst()):"-"+t}
            else if entry.isEmpty {entry=["-0"]}
            else if let t=last,!Self.operators.contains(t),!t.hasSuffix("(") {entry=["−("]+entry+[")"]}
        case "E":
            if let t=last,Self.isNumber(t),!t.contains("E") {fresh=false;entry.append("E")} else if last==nil {entry=["1","E"]}
        case "mc":memory=0
        case "m+","m−":if let v=try? evaluate(entry),v.isFinite {memory+=k=="m+" ? v:-v}
        case "mr":operand(Formula.text(memory,digits:15))
        case "Rand":operand(Formula.text(Double.random(in:0..<1)))
        case "=":equals()
        case "%","!","²","³","⁻¹","^","ʸ√",")":
            fresh=false
            if entry.isEmpty {if k==")" {return};entry=["0"]}
            entry.append(k)
        default:
            guard k.utf8.count<=12,k.unicodeScalars.allSatisfy({$0.value>32 && $0.value != 127}) else {return}
            operand(k)
        }
    }
    /// A number, a constant or the beginning of a function. After a result it starts something new.
    private mutating func operand(_ t:String) {
        if fresh {entry=[];past="";fresh=false}
        if t.first!.isNumber,Self.isNumber(entry.last) {entry.append("×")}
        if t.hasSuffix("^") {entry+=[String(t.dropLast()),"^"]} else {entry.append(t)}
    }
    private mutating func equals() {
        var sum=entry
        if fresh {if again.isEmpty {return};sum+=again}
        if let t=sum.last,Self.operators.contains(t) {sum.removeLast()}
        guard !sum.isEmpty else {return}
        do {
            let v=try evaluate(sum)
            var open=sum.reduce(0){$0+$1.filter{$0=="("}.count-$1.filter{$0==")"}.count}
            while open>0 {sum.append(")");open-=1}
            let result=Formula.text(v)
            past=sum.map(Self.shown).joined()
            if sum.count>1 || !Self.isNumber(sum[0]) {
                record(past,Self.shown(result),number:v)
            }
            again=sum.count>=3 && Self.operators.contains(sum[sum.count-2]) && Self.isNumber(sum.last) ? Array(sum.suffix(2)):[]
            if v.isFinite {entry=[result];fresh=true} else {problem=result;entry=[]}
        } catch {
            problem="Error";past=(error as? FormulaError)?.text ?? "";entry=[]
        }
    }
}
private extension String {
    var replacingMinus:String {String(map{$0=="-" ? "−":$0})}
}
