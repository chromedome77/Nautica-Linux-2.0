import Foundation

@main struct CloudTests {
    static func main()throws {
        let sample=CloudRepository(id:42,full_name:"sample/.github",description:"Project profile",visibility:"private",admin:true,archived:false,fork:false)
        let data=try JSONEncoder().encode(Array(repeating:sample,count:405))
        let rows=try CloudRepository.decode(data)
        precondition(rows.count==405 && rows.last?.mark=="PRIVATE")
        precondition(rows[0].key=="https://github.com/sample/.github")
        precondition(sample.permits("public") && sample.permits("delete") && !sample.permits("private"))
        let shared=CloudRepository(id:43,full_name:"group/notes",description:"",visibility:"public",admin:false,archived:false,fork:false)
        precondition(shared.permits("download") && !shared.permits("delete") && !shared.permits("private"))
        let wrong=CloudRepository(id:44,full_name:"owner/..",description:"",visibility:"public",admin:false,archived:false,fork:false)
        precondition((try? CloudRepository.decode(JSONEncoder().encode([wrong])))==nil)
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:temp)}
        let repo=Repository(folder:temp.path)
        _=try repo.git(["init","-q","-b","main"])
        try "hello".write(to:temp.appendingPathComponent("one"),atomically:true,encoding:.utf8)
        let files=try repo.load(.changes)
        precondition(files.count==1 && files.first?.cloud==nil && files.first?.mark=="??")
        print("Catalog, URL validation, permissions and local Git passed")
    }
}
