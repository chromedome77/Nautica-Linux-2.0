@main
struct FileNamesTest {
    static func main() {
        let names=["Notes.txt","Notes.txt","NOTES.TXT","Notes old.md","e\u{301}té","ÉTÉ","👩‍💻","İstanbul","semi;colon","한","abc","def",""]
        let keys=names.indices.map(String.init)
        var reads=0
        func title(_ key:String)->String {reads+=1;return names[Int(key)!]}
        let index=FileNameIndex(keys,title:title)
        precondition(index.matches("",limit:2)==["0","1"] && reads==0)
        for query in ["otes","TXT","old","e","É","e\u{301}té","👩","👩‍💻","i","i\u{307}","\u{37e}","한","abcdef","cd","",String(repeating:"x",count:300)] {
            let expected=keys.filter{query.isEmpty || names[Int($0)!].lowercased().contains(query.lowercased())}
            for n in [0,1,2,8,100,Int.max] {
                precondition(index.matches(query,limit:n)==Array(expected.prefix(n)),query)
            }
        }
        precondition(reads==names.count)
        let items=keys.map{($0,"file")}
        let ordered=sortedByTitle(items,title)
        precondition(ordered.map{$0.0}==keys.sorted{names[Int($0)!].lowercased()<names[Int($1)!].lowercased()})
        precondition(reads==2*names.count)
        precondition(FileNameIndex([],title:title).matches("abc").isEmpty)
        let mixed=["Alpine.png","Zephyr.JPG","Cove.jpg","Sub.dir","Dune.PNG","Bright.md",
                   "Notes.2027.csv","Sample",".profile","End.","COVE.JPG","Archive.tar.gz"]
        var titles=0
        let byKind=sortedByKind(mixed.map{($0,"file")},title:{titles+=1;return $0},isFolder:{$0=="Sub.dir"})
        precondition(byKind.map{$0.0}==["Sub.dir",".profile","End.","Sample","Notes.2027.csv","Archive.tar.gz",
                                         "Cove.jpg","COVE.JPG","Zephyr.JPG","Bright.md","Alpine.png","Dune.PNG"])
        precondition(titles==mixed.count)
        print("File searches, Unicode boundaries, result limits and stable Finder name and extension order passed.")
    }
}
