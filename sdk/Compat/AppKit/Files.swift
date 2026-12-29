// Files and folders as values, the way documents read and write them.
import Foundation

public final class FileWrapper: @unchecked Sendable {
	public struct WritingOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let atomic = WritingOptions(rawValue: 1), withNameUpdating = WritingOptions(rawValue: 2) }
	public struct ReadingOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let immediate = ReadingOptions(rawValue: 1), withoutMapping = ReadingOptions(rawValue: 2) }
	public private(set) var regularFileContents: Data?, fileWrappers: [String: FileWrapper]?, symbolicLinkDestinationURL: URL?
	public var filename: String?, preferredFilename: String?, fileAttributes: [String: Any] = [:]
	public var isDirectory: Bool { fileWrappers != nil }
	public var isRegularFile: Bool { regularFileContents != nil }
	public var isSymbolicLink: Bool { symbolicLinkDestinationURL != nil }
	public init(regularFileWithContents data: Data) { regularFileContents = data }
	public init(directoryWithFileWrappers all: [String: FileWrapper]) { fileWrappers = all; for (n, w) in all { w.preferredFilename = w.preferredFilename ?? n; w.filename = n } }
	public init(symbolicLinkWithDestinationURL url: URL) { symbolicLinkDestinationURL = url }
	public init(url: URL, options: ReadingOptions = []) throws {
		filename = url.lastPathComponent; preferredFilename = filename
		var folder: ObjCBool = false
		guard FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) else { throw CocoaError(.fileReadNoSuchFile) }
		if folder.boolValue { fileWrappers = try Dictionary(uniqueKeysWithValues: FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).map { ($0.lastPathComponent, try FileWrapper(url: $0)) }) } else { regularFileContents = try Data(contentsOf: url) }
	}
	public func write(to url: URL, options: WritingOptions = [], originalContentsURL: URL?) throws {
		if let d = regularFileContents { try d.write(to: url, options: options.contains(.atomic) ? .atomic : []) }
		else if let to = symbolicLinkDestinationURL { try FileManager.default.createSymbolicLink(at: url, withDestinationURL: to) }
		else if let all = fileWrappers { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true); for (n, w) in all { try w.write(to: url.appendingPathComponent(n), options: options, originalContentsURL: nil) } }
	}
	@discardableResult public func addFileWrapper(_ w: FileWrapper) -> String { let name = w.preferredFilename ?? "File"; var n = name, k = 2; while fileWrappers?[n] != nil { n = "\(name) \(k)"; k += 1 }; w.filename = n; fileWrappers?[n] = w; return n }
	@discardableResult public func addRegularFile(withContents d: Data, preferredFilename: String) -> String { let w = FileWrapper(regularFileWithContents: d); w.preferredFilename = preferredFilename; return addFileWrapper(w) }
	public func removeFileWrapper(_ w: FileWrapper) { if let n = fileWrappers?.first(where: { $0.value === w })?.key { fileWrappers?[n] = nil } }
	public func matchesContents(of url: URL) -> Bool { regularFileContents == (try? Data(contentsOf: url)) }
}
