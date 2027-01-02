/// Sizes as Finder on a Mac writes them: a thousand bytes are one KB, small files show whole KB.
public enum FileSize {
    public static func text(_ bytes:Int)->String {
        if bytes<1000 {return bytes==1 ? "1 byte":"\(max(0,bytes)) bytes"}
        // What rounds up to a thousand belongs to the next unit.
        if bytes<999_500 {return "\((bytes+500)/1000) KB"}
        for (name,unit,places) in [("MB",1_000_000,1),("GB",1_000_000_000,2),("TB",1_000_000_000_000,2)] {
            let scale=places==1 ? 10:100
            let n=(bytes/unit)*scale+((bytes%unit)*scale+unit/2)/unit
            if n<1000*scale || name=="TB" {
                var part=String(n%scale)
                while part.count<places {part="0"+part}
                while part.hasSuffix("0") {part.removeLast()}
                return "\(n/scale)"+(part.isEmpty ? "":"."+part)+" "+name
            }
        }
        return ""
    }
}
