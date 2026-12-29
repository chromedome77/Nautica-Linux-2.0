import Foundation

/// Local documents are references. The app server has a separate input type for images.
struct Attachment: Identifiable {
    enum Kind { case image, file, audio, skill, mention }
    static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "webp", "gif"]
    let id = UUID()
    let name: String
    let kind: Kind
    var path: String?
    var bytes: Int64?
    var inlineImage: Data?

    static func size(at path: String) -> Int64? {
        let fm = FileManager.default
        guard let info = try? fm.attributesOfItem(atPath: path),
              info[.type] as? FileAttributeType == .typeRegular, fm.isReadableFile(atPath: path)
        else { return nil }
        return (info[.size] as? NSNumber)?.int64Value
    }

    static func local(_ url: URL) -> Attachment? {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { return nil }
        let file = url.resolvingSymlinksInPath()
        guard let bytes = size(at: file.path) else { return nil }
        let image = imageTypes.contains(file.pathExtension.lowercased())
        return Attachment(name: file.lastPathComponent, kind: image ? .image : .file, path: file.path, bytes: bytes)
    }

    static func pasted(_ data: Data) -> Attachment {
        Attachment(name: "Pasted image.png", kind: .image, bytes: Int64(data.count), inlineImage: data)
    }

    // Recognize a single Finder/Terminal path without interpreting shell expressions.
    static func pathInText(_ text: String) -> URL? {
        guard text.utf8.count < 4096 else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.contains(where: \.isNewline) else { return nil }
        if value.hasPrefix("file:///") { return URL(string: value) }
        guard value.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: value.replacingOccurrences(of: "\\ ", with: " "))
    }

    static func history(_ part: JSON) -> Attachment {
        let type = part["type"] as? String
        let raw = part["path"] as? String
        let path = raw?.hasPrefix("/") == true ? raw : nil
        let name = part["name"] as? String ?? raw.map { URL(fileURLWithPath: $0).lastPathComponent }
        let size = path.flatMap(size(at:))
        switch type {
        case "image", "localImage":
            let url = part["url"] as? String ?? ""
            if url.hasPrefix("data:image/"), let comma = url.firstIndex(of: ","),
               url[..<comma].hasSuffix(";base64"), let data = Data(base64Encoded: String(url[url.index(after: comma)...])) {
                let format = url.dropFirst(11).prefix(while: { $0.isLetter })
                return Attachment(name: name ?? "Image." + format, kind: .image, bytes: Int64(data.count), inlineImage: data)
            }
            return Attachment(name: name ?? "Image", kind: .image, path: path, bytes: size)
        case "audio", "localAudio": return Attachment(name: name ?? "Audio", kind: .audio, path: path, bytes: size)
        case "mention": return Attachment(name: name ?? "Mention", kind: .mention, path: path, bytes: size)
        case "skill": return Attachment(name: name ?? "Skill", kind: .skill)
        default: return Attachment(name: name ?? "File", kind: .file, path: path, bytes: size)
        }
    }
}

struct Draft {
    var text = ""
    var files = [Attachment]()

    private static let marker = "Attached local files: "
    private static let placeholder = "[Local files]"

    var input: [JSON] {
        var prompt = text
        var elements = [JSON]()
        let paths = files.filter { $0.kind == .file }.compactMap(\.path)
        if !paths.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            let start = prompt.utf8.count
            if !prompt.isEmpty { prompt += "\n\n" }
            prompt += Self.marker + String(decoding: try! encoder.encode(paths), as: UTF8.self)
            elements = [["byteRange": ["start": start, "end": prompt.utf8.count], "placeholder": Self.placeholder]]
        }
        var result: [JSON] = []
        if !prompt.isEmpty { result.append(["type": "text", "text": prompt, "text_elements": elements]) }
        for file in files where file.kind == .image {
            if let path = file.path { result.append(["type": "localImage", "path": path]) }
            else if let data = file.inlineImage {
                result.append(["type": "image", "url": "data:image/png;base64," + data.base64EncodedString()])
            }
        }
        return result
    }

    init(text: String = "", files: [Attachment] = []) {
        self.text = text
        self.files = files
    }

    init(content: [JSON]) {
        var lines = [String]()
        for item in content {
            guard var line = item["text"] as? String else {
                files.append(Attachment.history(item))
                continue
            }
            // Only fold the exact local-file span we wrote. Leave ordinary user text alone.
            if let span = (item["text_elements"] as? [JSON])?.last,
               span["placeholder"] as? String == Self.placeholder, let range = span["byteRange"] as? [String: Int],
               let start = range["start"], start >= 0, start < line.utf8.count, range["end"] == line.utf8.count {
                let prefix = (start == 0 ? "" : "\n\n") + Self.marker
                let tail = String(decoding: line.utf8.dropFirst(start), as: UTF8.self)
                if tail.hasPrefix(prefix),
                   let paths = try? JSONDecoder().decode([String].self, from: Data(tail.dropFirst(prefix.count).utf8)),
                   !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") }) {
                    line = String(decoding: line.utf8.prefix(start), as: UTF8.self)
                    files += paths.map { Attachment.history(["type": "file", "path": $0]) }
                }
            }
            lines.append(line)
        }
        text = lines.joined(separator: "\n")
    }
}
