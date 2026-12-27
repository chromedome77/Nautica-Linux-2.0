/// Numeric Spotlight queries, with no external interpreter or process.
public struct Arithmetic {
    private let input:[Character]
    private var index=0
    private init(_ text:String) {input=Array(text)}
    public static func evaluate(_ text:String)->Double? {
        guard text.utf8.count<=96,text.contains(where:{"+-*/".contains($0)}) else {return nil}
        var parser=Arithmetic(text)
        guard let value=parser.expression(),parser.index==parser.input.count,value.isFinite else {return nil}
        return value
    }
    private mutating func take(_ token:Character)->Bool {
        while index<input.count && input[index]==" " {index+=1}
        if index<input.count && input[index]==token {index+=1;return true}
        return false
    }
    private mutating func expression()->Double? {
        guard var value=term() else {return nil}
        while true {
            let plus=take("+")
            guard plus || take("-") else {return value}
            guard let rhs=term() else {return nil}
            value+=plus ? rhs:-rhs
        }
    }
    private mutating func term()->Double? {
        guard var value=factor() else {return nil}
        while true {
            let mul=take("*")
            guard mul || take("/") else {return value}
            guard let rhs=factor(),mul || rhs != 0 else {return nil}
            value=mul ? value*rhs:value/rhs
        }
    }
    private mutating func factor()->Double? {
        let sign=take("-") ? -1.0:1.0
        if take("(") {
            guard let value=expression(),take(")") else {return nil}
            return value*sign
        }
        let start=index
        while index<input.count && "0123456789.".contains(input[index]) {index+=1}
        guard let number=Double(String(input[start..<index])) else {return nil}
        return sign*number
    }
}
