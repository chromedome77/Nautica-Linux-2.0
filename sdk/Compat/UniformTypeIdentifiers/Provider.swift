// What is dragged or dropped, in the forms that it comes in.
import Foundation

public protocol NSItemProviderReading { static func _read(_ p: NSItemProvider) -> Self? }
extension String: NSItemProviderReading { public static func _read(_ p: NSItemProvider) -> String? { p._text } }
extension NSString: NSItemProviderReading { public static func _read(_ p: NSItemProvider) -> Self? { p._text.map { Self(string: $0) } } }
extension URL: NSItemProviderReading { public static func _read(_ p: NSItemProvider) -> URL? { p._url } }

public final class NSItemProvider: @unchecked Sendable {
	/// By MIME type, the best form first.
	public private(set) var _forms: [(type: String, data: () -> Data?)] = []
	public private(set) var _object: Any?
	public var suggestedName: String?
	public init() {}
	public init(object: Any) {
		_object = object
		if let u = object as? URL ?? (object as? NSURL).map({ $0 as URL }) { _url(u) }
		else if let t = object as? String ?? (object as? NSString).map({ $0 as String }) { _forms = [("text/plain;charset=utf-8", { Data(t.utf8) })] }
	}
	public convenience init?(contentsOf url: URL?) { guard let url else { return nil }; self.init(object: url) }
	public init(item: Any?, typeIdentifier: String?) {
		_object = item
		if let u = item as? URL { _url(u) } else if let d = item as? Data { _forms = [(NSItemProvider._mime(typeIdentifier ?? "public.data"), { d })] } else if let t = item as? String { _forms = [("text/plain;charset=utf-8", { Data(t.utf8) })] }
	}
	private func _url(_ u: URL) { suggestedName = u.lastPathComponent; _forms = [("text/uri-list", { Data((u.absoluteString + "\r\n").utf8) }), ("text/plain;charset=utf-8", { Data((u.isFileURL ? u.path : u.absoluteString).utf8) })] }
	/// For what another program offers.
	public init(_type: String, _data: Data) { _forms = [(_type, { _data })] }
	public func _add(_ type: String, _ data: @escaping () -> Data?) { _forms.append((type, data)) }
	/// Types that only Mac apps know travel under their own names, also between two programs.
	private static let own = "application/vnd.pacific.uti;id="
	public static func _type(_ mime: String) -> String { mime.hasPrefix(own) ? String(mime.dropFirst(own.count)) : mime.hasPrefix("text/plain") ? "public.utf8-plain-text" : UTType(mimeType: mime)?.identifier ?? "public.data" }
	public static func _mime(_ id: String) -> String { let m = UTType(id)?.preferredMIMEType ?? (id == "public.data" ? "application/octet-stream" : own + id); return m == "text/plain" ? "text/plain;charset=utf-8" : m }
	public func registerDataRepresentation(forTypeIdentifier id: String, visibility: Int = 0, loadHandler: @escaping (@escaping (Data?, Error?) -> Void) -> Progress?) {
		_forms.append((NSItemProvider._mime(id), { var got: Data?; let done = DispatchSemaphore(value: 0); _ = loadHandler { d, _ in got = d; done.signal() }; _ = done.wait(timeout: .now() + 5); return got }))
	}

	public var _url: URL? {
		if let u = _object as? URL { return u }
		guard let d = _forms.first(where: { $0.type == "text/uri-list" })?.data(), let line = String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline).first(where: { !$0.hasPrefix("#") }) else { return nil }
		return URL(string: String(line))
	}
	public var _text: String? { _object as? String ?? _forms.first { $0.type.hasPrefix("text/plain") }?.data().map { String(decoding: $0, as: UTF8.self) } ?? _url?.absoluteString }
	public var _bytes: Data? { if let d = _object as? Data { return d }; if let u = _url, u.isFileURL { return try? Data(contentsOf: u) }; return _forms.first?.data() }
	public var registeredTypeIdentifiers: [String] {
		if let u = _url { return u.isFileURL ? ["public.file-url", "public.url"] : ["public.url"] }
		// Before it is known which files they are.
		return _forms.flatMap { f in f.type == "text/uri-list" ? ["public.file-url", "public.url"] : [NSItemProvider._type(f.type)] }
	}
	public func hasItemConformingToTypeIdentifier(_ id: String) -> Bool {
		if registeredTypeIdentifiers.contains(id) { return true }
		guard let wanted = UTType(id) else { return false }
		// A picture that comes as a file is a picture too.
		if let u = _url, u.isFileURL, let kind = UTType(filenameExtension: u.pathExtension), kind.conforms(to: wanted) { return true }
		return registeredTypeIdentifiers.contains { UTType($0)?.conforms(to: wanted) ?? false }
	}
	public func canLoadObject<T: NSItemProviderReading>(ofClass type: T.Type) -> Bool { T._read(self) != nil }
	@discardableResult public func loadObject<T: NSItemProviderReading>(ofClass type: T.Type, completionHandler: @escaping (T?, Error?) -> Void) -> Progress { let v = T._read(self); DispatchQueue.global().async { completionHandler(v, v == nil ? CocoaError(.fileReadUnknown) : nil) }; return Progress(totalUnitCount: 1) }
	public func loadItem(forTypeIdentifier id: String, options: [AnyHashable: Any]? = nil, completionHandler: ((Any?, Error?) -> Void)? = nil) {
		// Files come as the bytes of their address, as on a Mac.
		let v: Any?
		if id == "public.file-url" || id == "public.url" { v = _url.map { Data($0.absoluteString.utf8) } } else if id.contains("text") { v = _text } else { v = _bytes }
		DispatchQueue.global().async { completionHandler?(v, v == nil ? CocoaError(.fileReadUnknown) : nil) }
	}
	public func loadItem(forTypeIdentifier id: String, options: [AnyHashable: Any]? = nil) async throws -> Any { try await withCheckedThrowingContinuation { c in loadItem(forTypeIdentifier: id, options: options) { v, e in nonisolated(unsafe) let v = v; if let v { c.resume(returning: v) } else { c.resume(throwing: e ?? CocoaError(.fileReadUnknown)) } } } }
	@discardableResult public func loadDataRepresentation(forTypeIdentifier id: String, completionHandler: @escaping (Data?, Error?) -> Void) -> Progress { let d = _bytes; DispatchQueue.global().async { completionHandler(d, d == nil ? CocoaError(.fileReadUnknown) : nil) }; return Progress(totalUnitCount: 1) }
	@discardableResult public func loadFileRepresentation(forTypeIdentifier id: String, completionHandler: @escaping (URL?, Error?) -> Void) -> Progress {
		let file = _url, bytes = file == nil ? _bytes : nil
		DispatchQueue.global().async {
			if let file, file.isFileURL { completionHandler(file, nil); return }
			guard let bytes else { completionHandler(nil, CocoaError(.fileReadUnknown)); return }
			let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + (id == "public.png" ? ".png" : id == "public.jpeg" ? ".jpg" : ""))
			do { try bytes.write(to: place); completionHandler(place, nil); try? FileManager.default.removeItem(at: place) } catch { completionHandler(nil, error) }
		}
		return Progress(totalUnitCount: 1)
	}
}
