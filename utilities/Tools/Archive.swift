import Glibc
import ArchiveC
import Foundation

let fm = FileManager.default
let cap: Int64 = 4<<30

func readArchive(_ file: URL, to output: URL?) throws -> [Entry] {
    guard let a = archive_read_new() else { throw Failure("Archive reader unavailable.") }
    defer { archive_read_free(a) }
    archive_read_support_filter_all(a)
    archive_read_support_format_all(a)
    guard archive_read_open_filename(a,file.path,65536) == ARCHIVE_OK else { throw Failure("Choose a readable archive.") }
    var entries = [Entry](), seen = Set<String>(), total: Int64 = 0, actual: Int64 = 0, item: OpaquePointer?
    var buffer = [UInt8](repeating:0,count:65536)
    while true {
        let rc = archive_read_next_header(a,&item)
        if rc == ARCHIVE_EOF { break }
        guard rc == ARCHIVE_OK, let e = item, let ptr = archive_entry_pathname_utf8(e), let raw = String(validatingUTF8:ptr) else { throw Failure("Damaged archive or unreadable file names.") }
        let parts = raw.split(separator:"/").filter { $0 != "." }
        let directory = archive_entry_filetype(e) == S_IFDIR
        guard !raw.hasPrefix("/"), !raw.contains("\\"), !parts.contains(".."), raw.utf8.count < 4096,
              !raw.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains),
              archive_entry_hardlink(e) == nil, archive_entry_symlink(e) == nil,
              directory || archive_entry_filetype(e) == S_IFREG, archive_entry_is_encrypted(e) == 0
        else { throw Failure("This archive contains links, encrypted entries, special files or unsafe paths.") }
        if parts.isEmpty && directory { continue }
        let path = parts.joined(separator:"/"), bytes = archive_entry_size(e)
        guard !path.isEmpty, seen.insert(path).inserted else { throw Failure("Empty or duplicate archive path.") }
        guard entries.count < 50_000, bytes >= 0, bytes <= cap-total else { throw Failure("Limit of 50,000 entries or 4 GiB exceeded.") }
        total += bytes
        entries.append(Entry(path:path,bytes:bytes,directory:directory))
        guard let root = output else { continue }
        let dest = root.appendingPathComponent(path)
        try fm.createDirectory(at:directory ? dest : dest.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if directory { continue }
        let fd = open(dest.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0o600)
        guard fd >= 0 else { throw Failure("A filename conflicts with another entry.") }
        let sink = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? sink.close() }
        while true {
            let n = buffer.withUnsafeMutableBytes { archive_read_data(a,$0.baseAddress,$0.count) }
            if n == 0 { break }
            guard n > 0, actual + Int64(n) <= cap else { throw Failure("Invalid archive data or extraction limit reached.") }
            actual += Int64(n)
            try sink.write(contentsOf:Data(buffer.prefix(n)))
        }
        try sink.close()
    }
    guard archive_read_close(a) == ARCHIVE_OK else { throw Failure("Archive is incomplete.") }
    return entries
}

func create(_ sources: [URL],_ dest: URL) throws {
    guard let folder = sources.first?.deletingLastPathComponent(),sources.allSatisfy({$0.deletingLastPathComponent()==folder && !$0.lastPathComponent.isEmpty && !$0.lastPathComponent.hasPrefix("@") && !dest.path.hasPrefix($0.path+"/")}) else { throw Failure("Choose items in one folder and save outside them.") }
    let zip = dest.pathExtension.lowercased() == "zip"
    guard zip || dest.lastPathComponent.lowercased().hasSuffix(".tar.gz") else { throw Failure("Use .zip or .tar.gz for the new archive.") }
    let tmp = dest.deletingLastPathComponent().appendingPathComponent(".pack-"+UUID().uuidString)
    defer { try? fm.removeItem(at:tmp) }
    _ = try command("/usr/bin/bsdtar",["-c",zip ? "--format=zip" : "-z","-f",tmp.path,"-C",folder.path,"--"] + sources.map(\.lastPathComponent),seconds:500)
    _ = try readArchive(tmp,to:nil)
    guard link(tmp.path,dest.path)==0 else { throw Failure("Choose a new name on a writable disk.") }
}

@main struct ArchiveTool {
    static func main() {
        umask(0o077)
        _ = setlocale(LC_ALL,"")
        let args = CommandLine.arguments
        do {
            guard args.count>=3 else { throw Failure("Choose an archive.") }
            let file = URL(fileURLWithPath:args[2])
            switch args[1] {
            case "list":
                FileHandle.standardOutput.write(try JSONEncoder().encode(readArchive(file,to:nil)))
            case "extract" where args.count == 4:
                let dest = URL(fileURLWithPath:args[3])
                guard mkdir(dest.path,0o700)==0 else { throw Failure("Choose a new folder name. Existing items are never replaced.") }
                do { _ = try readArchive(file,to:dest) }
                catch { try? fm.removeItem(at:dest); throw error }
            case "create" where args.count >= 4:
                try create(args.dropFirst(3).map{ URL(fileURLWithPath:$0) },file)
            default: throw Failure("Unsupported archive action.")
            }
        } catch { print(error.localizedDescription); exit(1) }
    }
}
