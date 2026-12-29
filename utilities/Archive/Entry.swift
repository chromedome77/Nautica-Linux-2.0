import Foundation
struct Entry: Codable, Identifiable {
    let path: String, bytes: Int64, directory: Bool
    var id: String { path }
    var size: String { directory ? "Folder" : ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file) }
}
