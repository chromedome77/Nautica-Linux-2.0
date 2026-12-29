// Uniform type identifiers: what kind of thing a file or a drop is, and which kinds belong to which.
import Foundation

public struct UTTagClass: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let filenameExtension = UTTagClass(rawValue: "public.filename-extension"), mimeType = UTTagClass(rawValue: "public.mime-type") }
public struct UTType: Hashable, Codable, Sendable, CustomStringConvertible, Identifiable {
	public let identifier: String
	public init(from d: Decoder) throws { identifier = try d.singleValueContainer().decode(String.self) }
	public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(identifier) }
	private init(id: String) { identifier = id }
	/// What an app declares itself, and what each one is a kind of.
	nonisolated(unsafe) private static var declared: [String: [String]] = [:]
	private static let guarded = NSLock()
	private static func own(_ id: String) -> [String]? { guarded.withLock { declared[id] } }
	public init?(_ identifier: String) { if Self.table[identifier] == nil, Self.own(identifier) == nil { return nil }; self.init(id: identifier) }
	public init(exportedAs identifier: String, conformingTo parent: UTType? = nil) { self.init(id: identifier); if Self.table[identifier] == nil { Self.guarded.withLock { if Self.declared[identifier] == nil || parent != nil { Self.declared[identifier] = [(parent ?? .data).identifier] } } } }
	public init(importedAs identifier: String, conformingTo parent: UTType? = nil) { self.init(exportedAs: identifier, conformingTo: parent) }
	public init?(filenameExtension ext: String, conformingTo: UTType = .data) { let e = ext.lowercased(); self.init(id: Self.byExtension[e] ?? "dyn.\(e)") }
	public init?(mimeType: String, conformingTo: UTType = .data) { guard let k = Self.byMime[mimeType.lowercased()] else { return nil }; self.init(id: k) }
	public var id: String { identifier }
	public var description: String { identifier }
	public var preferredFilenameExtension: String? { identifier.hasPrefix("dyn.") ? String(identifier.dropFirst(4)) : Self.table[identifier]?.ext.first }
	public var preferredMIMEType: String? { Self.table[identifier]?.mime }
	public var localizedDescription: String? { Self.table[identifier]?.name }
	public var tags: [UTTagClass: [String]] { [.filenameExtension: Self.table[identifier]?.ext ?? [], .mimeType: preferredMIMEType.map { [$0] } ?? []] }
	public var isDynamic: Bool { identifier.hasPrefix("dyn.") }
	public var isDeclared: Bool { Self.table[identifier] != nil }
	public var isPublic: Bool { identifier.hasPrefix("public.") }
	public var supertypes: Set<UTType> { var all: Set<UTType> = [], next = Self.parents(identifier); while let p = next.popLast() { if all.insert(UTType(id: p)).inserted { next += Self.parents(p) } }; return all }
	public func conforms(to other: UTType) -> Bool { self == other || supertypes.contains(other) }
	public func isSupertype(of other: UTType) -> Bool { self != other && other.conforms(to: self) }
	public func isSubtype(of other: UTType) -> Bool { self != other && conforms(to: other) }
	private static func parents(_ id: String) -> [String] { table[id]?.parents ?? own(id) ?? (id.hasPrefix("dyn.") ? ["public.data"] : []) }

	struct Entry { let parents: [String], ext: [String], mime: String?, name: String }
	private static let list = """
	public.item||||Item
	public.content||||Content
	public.data|public.item|||Data
	public.composite-content|public.content|||Document
	public.directory|public.item|||Directory
	public.folder|public.directory|||Folder
	public.volume|public.folder|||Volume
	com.apple.package|public.directory|||Package
	com.apple.bundle|public.directory|||Bundle
	com.apple.application|public.item|||Application
	com.apple.application-bundle|com.apple.application com.apple.bundle com.apple.package|app||Application
	public.executable|public.data|||Executable
	public.symlink|public.item|||Alias
	public.url|public.data|||URL
	public.file-url|public.url|||File URL
	public.text|public.data public.content|||Text
	public.plain-text|public.text|txt text|text/plain|Plain Text Document
	public.utf8-plain-text|public.plain-text||text/plain;charset=utf-8|Plain Text
	public.utf16-plain-text|public.plain-text|||Plain Text
	public.rtf|public.text|rtf|text/rtf|Rich Text Document
	public.html|public.text|html htm|text/html|HTML Document
	public.xml|public.text|xml|application/xml|XML Document
	public.json|public.text|json|application/json|JSON Document
	public.yaml|public.text|yaml yml|application/yaml|YAML Document
	net.daringfireball.markdown|public.plain-text|md markdown|text/markdown|Markdown Document
	public.delimited-values-text|public.text|||Table
	public.comma-separated-values-text|public.delimited-values-text|csv|text/csv|CSV Document
	public.tab-separated-values-text|public.delimited-values-text|tsv|text/tab-separated-values|TSV Document
	public.log|public.plain-text|log||Log File
	com.apple.property-list|public.data|plist|application/x-plist|Property List
	public.source-code|public.plain-text|||Source Code
	public.swift-source|public.source-code|swift|text/x-swift|Swift Source
	public.c-source|public.source-code|c|text/x-csrc|C Source
	public.c-header|public.source-code|h|text/x-chdr|C Header Source
	public.c-plus-plus-source|public.source-code|cpp cc cxx|text/x-c++src|C++ Source
	public.objective-c-source|public.source-code|m|text/x-objcsrc|Objective-C Source
	public.script|public.source-code|||Script
	public.shell-script|public.script|sh bash zsh|application/x-sh|Shell Script
	public.python-script|public.script|py|text/x-python|Python Script
	public.ruby-script|public.script|rb|text/x-ruby|Ruby Script
	public.perl-script|public.script|pl|text/x-perl|Perl Script
	com.netscape.javascript-source|public.source-code public.executable|js|text/javascript|JavaScript
	public.image|public.data public.content|||Image
	public.png|public.image|png|image/png|PNG Image
	public.jpeg|public.image|jpg jpeg jpe|image/jpeg|JPEG Image
	com.compuserve.gif|public.image|gif|image/gif|GIF Image
	public.tiff|public.image|tiff tif|image/tiff|TIFF Image
	com.microsoft.bmp|public.image|bmp|image/bmp|Windows Bitmap Image
	com.microsoft.ico|public.image|ico|image/vnd.microsoft.icon|Windows Icon Image
	com.apple.icns|public.image|icns|image/x-icns|Apple Icon Image
	org.webmproject.webp|public.image|webp|image/webp|WebP Image
	public.heic|public.heif-standard|heic|image/heic|HEIF Image
	public.heif|public.heif-standard|heif|image/heif|HEIF Image
	public.heif-standard|public.image|||HEIF Image
	public.svg-image|public.image public.xml|svg|image/svg+xml|SVG Document
	public.camera-raw-image|public.image|||RAW Image
	com.adobe.pdf|public.data public.composite-content|pdf|application/pdf|PDF Document
	public.audiovisual-content|public.data public.content|||Audiovisual
	public.movie|public.audiovisual-content|||Movie
	public.video|public.movie|||Video
	public.audio|public.audiovisual-content|||Audio
	public.mpeg-4|public.movie|mp4 m4v|video/mp4|MPEG-4 Movie
	com.apple.quicktime-movie|public.movie|mov qt|video/quicktime|QuickTime Movie
	public.mpeg|public.movie|mpg mpeg|video/mpeg|MPEG Movie
	public.avi|public.movie|avi|video/x-msvideo|AVI Movie
	org.matroska.mkv|public.movie|mkv|video/x-matroska|Matroska Movie
	org.webmproject.webm|public.movie|webm|video/webm|WebM Movie
	public.mp3|public.audio|mp3|audio/mpeg|MP3 Audio
	public.mpeg-4-audio|public.audio|m4a|audio/mp4|MPEG-4 Audio
	com.microsoft.waveform-audio|public.audio|wav|audio/x-wav|Waveform Audio
	public.aiff-audio|public.audio|aiff aif|audio/x-aiff|AIFF Audio
	public.midi-audio|public.audio|mid midi|audio/midi|MIDI Audio
	org.xiph.flac|public.audio|flac|audio/flac|FLAC Audio
	public.archive|public.data|||Archive
	public.zip-archive|public.archive|zip|application/zip|ZIP Archive
	org.gnu.gnu-zip-archive|public.archive|gz|application/gzip|Gzip Archive
	public.bzip2-archive|public.archive|bz2|application/x-bzip2|Bzip2 Archive
	public.tar-archive|public.archive|tar|application/x-tar|TAR Archive
	com.apple.disk-image|public.data|dmg|application/x-apple-diskimage|Disk Image
	public.disk-image|public.data|iso img||Disk Image
	public.font|public.data|ttf otf ttc||Font
	org.idpf.epub-container|public.data public.composite-content|epub|application/epub+zip|EPUB
	public.presentation|public.composite-content|||Presentation
	public.spreadsheet|public.content|||Spreadsheet
	public.database|public.data|||Database
	public.calendar-event|public.data|ics|text/calendar|Calendar Event
	public.vcard|public.text|vcf|text/vcard|Contact Card
	public.x509-certificate|public.data|cer crt der||Certificate
	com.rsa.pkcs-12|public.data|p12 pfx|application/x-pkcs12|Personal Information Exchange
	public.contact|public.item|||Contact
	public.bookmark|public.data|||Bookmark
	"""
	private static let table: [String: Entry] = {
		var all: [String: Entry] = [:]
		for line in list.split(separator: "\n") {
			let p = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
			all[p[0]] = Entry(parents: p[1].split(separator: " ").map(String.init), ext: p[2].split(separator: " ").map(String.init), mime: p[3].isEmpty ? nil : p[3], name: p[4])
		}
		return all
	}()
	private static let byExtension: [String: String] = { var d: [String: String] = [:]; for (k, v) in table { for e in v.ext { d[e] = k } }; return d }()
	private static let byMime: [String: String] = { var d: [String: String] = [:]; for (k, v) in table { if let m = v.mime { d[m] = k } }; return d }()

	private static func k(_ s: String) -> UTType { UTType(id: s) }
	public static let item = k("public.item"), content = k("public.content"), data = k("public.data"), compositeContent = k("public.composite-content"), directory = k("public.directory"), folder = k("public.folder"), volume = k("public.volume"), package = k("com.apple.package"), bundle = k("com.apple.bundle"), application = k("com.apple.application"), applicationBundle = k("com.apple.application-bundle"), executable = k("public.executable"), symbolicLink = k("public.symlink")
	public static let url = k("public.url"), fileURL = k("public.file-url"), text = k("public.text"), plainText = k("public.plain-text"), utf8PlainText = k("public.utf8-plain-text"), utf16PlainText = k("public.utf16-plain-text"), rtf = k("public.rtf"), html = k("public.html"), xml = k("public.xml"), json = k("public.json"), yaml = k("public.yaml"), propertyList = k("com.apple.property-list"), delimitedText = k("public.delimited-values-text"), commaSeparatedText = k("public.comma-separated-values-text"), tabSeparatedText = k("public.tab-separated-values-text"), log = k("public.log")
	public static let sourceCode = k("public.source-code"), swiftSource = k("public.swift-source"), cSource = k("public.c-source"), cHeader = k("public.c-header"), cPlusPlusSource = k("public.c-plus-plus-source"), objectiveCSource = k("public.objective-c-source"), script = k("public.script"), shellScript = k("public.shell-script"), pythonScript = k("public.python-script"), rubyScript = k("public.ruby-script"), perlScript = k("public.perl-script"), javaScript = k("com.netscape.javascript-source")
	public static let image = k("public.image"), png = k("public.png"), jpeg = k("public.jpeg"), gif = k("com.compuserve.gif"), tiff = k("public.tiff"), bmp = k("com.microsoft.bmp"), ico = k("com.microsoft.ico"), icns = k("com.apple.icns"), webP = k("org.webmproject.webp"), heic = k("public.heic"), heif = k("public.heif"), svg = k("public.svg-image"), rawImage = k("public.camera-raw-image"), pdf = k("com.adobe.pdf")
	public static let audiovisualContent = k("public.audiovisual-content"), movie = k("public.movie"), video = k("public.video"), audio = k("public.audio"), mpeg4Movie = k("public.mpeg-4"), quickTimeMovie = k("com.apple.quicktime-movie"), mpeg = k("public.mpeg"), avi = k("public.avi"), mp3 = k("public.mp3"), mpeg4Audio = k("public.mpeg-4-audio"), wav = k("com.microsoft.waveform-audio"), aiff = k("public.aiff-audio"), midi = k("public.midi-audio")
	public static let archive = k("public.archive"), zip = k("public.zip-archive"), gzip = k("org.gnu.gnu-zip-archive"), bz2 = k("public.bzip2-archive"), diskImage = k("com.apple.disk-image"), font = k("public.font"), epub = k("org.idpf.epub-container"), presentation = k("public.presentation"), spreadsheet = k("public.spreadsheet"), database = k("public.database"), calendarEvent = k("public.calendar-event"), vCard = k("public.vcard"), x509Certificate = k("public.x509-certificate"), pkcs12 = k("com.rsa.pkcs-12"), contact = k("public.contact"), internetLocation = k("public.url"), bookmark = k("public.bookmark")
}
extension URL {
	public func appendingPathExtension(for type: UTType) -> URL { type.preferredFilenameExtension.map { appendingPathExtension($0) } ?? self }
	public func appendingPathComponent(_ name: String, conformingTo type: UTType) -> URL { appendingPathComponent(name).appendingPathExtension(for: type) }
}
