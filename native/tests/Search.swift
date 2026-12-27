@main struct SearchTests {
    static func main() {
        var rows=[[String]]()
        while let line=readLine() {rows.append(line.split(separator:"\t").map(String.init))}
        let search=SettingsSearch(rows)
        for row in rows where row.count>=3 {
            precondition(search.matches(row[1]).first?.row==row,row[1])
        }
        for (term,id) in [("WiFi","wifi"),(" WI-FI password ","wifi"),("Date and Time","datetime"),
                          ("dark MODE","appearance"),("neutral frame","appearance"),("stroke","appearance"),("acrylic transparency","appearance"),("gradient logo","logo"),("size dock","dock"),("default browser","defaults"),
                          ("solid colors","wallpaper"),("background","wallpaper"),("system report","about"),("nextdns","vpn"),("control d","vpn"),("gmail","email"),("logo","logo"),("firewall","firewall")] {
            precondition(search.matches(term).first?.row[0]==id,term)
        }
        let mic=search.matches("microphone")
        precondition(mic.map{$0.row[0]}==["sound","privacy"] && mic[1].detail=="Microphone permissions")
        for term in ["","  ","---","no such setting"] {precondition(search.matches(term).isEmpty)}
        print("Passed settings titles, nested pages, related terms, ranking and empty results.")
    }
}
