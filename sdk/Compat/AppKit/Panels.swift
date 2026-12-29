// Open and save panels, the pasteboard, the look of the app, and what else AppKit code asks the system for.
import CPacific
@_exported import UniformTypeIdentifiers

@MainActor @preconcurrency open class NSSavePanel: NSPanel {
	open var message: String! = "", prompt: String! = "Save", nameFieldLabel: String! = "", nameFieldStringValue = ""
	open var directoryURL: URL?, allowedContentTypes: [UTType] = [], allowedFileTypes: [String]?, allowsOtherFileTypes = false
	open var canCreateDirectories = true, canSelectHiddenExtension = false, isExtensionHidden = false, showsHiddenFiles = false, showsTagField = false, treatsFilePackagesAsDirectories = false
	open var accessoryView: NSView?
	public fileprivate(set) var chosen: [URL] = []
	open var url: URL? { chosen.first }
	public init() { super.init(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true) }
	fileprivate var kind: Int32 { Int32(allowsOtherFileTypes ? PK_SAVE : PK_SAVE_TYPED) }
	fileprivate var several: Bool { false }
	private var endings: [String] { allowedFileTypes ?? allowedContentTypes.flatMap { $0 == .image ? ["png", "jpg", "jpeg", "gif", "tiff", "webp", "heic", "bmp"] : $0 == .text ? ["txt", "md", "csv", "json", "xml", "html", "swift", "py", "log"] : $0.preferredFilenameExtension.map { $0 == "jpg" ? ["jpg", "jpeg"] : [$0] } ?? [] } }
	private func ask(_ over: NSWindow?) -> NSApplication.ModalResponse {
		NSApplication.shared._start()
		let heading = title.isEmpty ? (message.isEmpty ? prompt! : message!) : title
		// A type without an ending, such as "any data", means that everything may be chosen.
		let types = allowedFileTypes == nil && allowedContentTypes.contains { $0.preferredFilenameExtension == nil && $0 != .image && $0 != .text && $0 != .folder } ? "" : endings.joined(separator: ";")
		let answer = pk_files((over ?? NSApp.keyWindow)?._handle, kind, heading, prompt, directoryURL?.path ?? "", nameFieldStringValue, types, several)
		guard let answer else { chosen = []; return .cancel }
		defer { pk_free(answer) }
		chosen = String(cString: answer).split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
		if let one = chosen.first { nameFieldStringValue = one.lastPathComponent; directoryURL = one.deletingLastPathComponent() }
		return .OK
	}
	@discardableResult open func runModal() -> NSApplication.ModalResponse { ask(nil) }
	open func begin(completionHandler done: @escaping (NSApplication.ModalResponse) -> Void) { DispatchQueue.main.async { done(self.ask(nil)) } }
	open func beginSheetModal(for w: NSWindow, completionHandler done: @escaping (NSApplication.ModalResponse) -> Void) { DispatchQueue.main.async { done(self.ask(w)) } }
	open func begin() async -> NSApplication.ModalResponse { ask(nil) }
	open func beginSheetModal(for w: NSWindow) async -> NSApplication.ModalResponse { ask(w) }
}
@MainActor @preconcurrency open class NSOpenPanel: NSSavePanel {
	open var canChooseFiles = true, canChooseDirectories = false, allowsMultipleSelection = false, resolvesAliases = true
	open var urls: [URL] { chosen }
	public override init() { super.init(); prompt = "Open" }
	fileprivate override var kind: Int32 { Int32((canChooseDirectories ? canChooseFiles ? PK_OPEN_BOTH : PK_OPEN_FOLDER : PK_OPEN)) }
	fileprivate override var several: Bool { allowsMultipleSelection }
}

public protocol NSPasteboardWriting { func _write(to board: NSPasteboard) }
open class NSPasteboard: NSObject {
	public struct PasteboardType: RawRepresentable, Hashable, Sendable {
		public let rawValue: String
		public init(rawValue: String) { self.rawValue = rawValue }
		public init(_ rawValue: String) { self.rawValue = rawValue }
		public static let string = PasteboardType("public.utf8-plain-text"), html = PasteboardType("public.html"), rtf = PasteboardType("public.rtf"), png = PasteboardType("public.png"), tiff = PasteboardType("public.tiff"), pdf = PasteboardType("com.adobe.pdf"), fileURL = PasteboardType("public.file-url"), URL = PasteboardType("public.url")
		/// The name that Linux programs use for it.
		var mime: String { ["public.utf8-plain-text": "text/plain", "public.plain-text": "text/plain", "NSStringPboardType": "text/plain", "public.html": "text/html", "public.rtf": "text/rtf", "public.png": "image/png", "public.tiff": "image/tiff", "com.adobe.pdf": "application/pdf", "public.file-url": "text/uri-list", "public.url": "text/uri-list"][rawValue] ?? (rawValue.contains("/") ? rawValue : NSItemProvider._mime(rawValue)) }
	}
	nonisolated(unsafe) public static let general = NSPasteboard()
	public struct Name: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public init(_ n: String) { rawValue = n }; public static let general = Name("general"), drag = Name("drag"), find = Name("find"), font = Name("font"), ruler = Name("ruler") }
	/// What it holds, unless it is the clipboard itself.
	var held: [(mime: String, data: Data)]?, changes = 0
	nonisolated(unsafe) private static var named: [Name: NSPasteboard] = [.general: general]
	override init() { super.init() }
	init(_held: [(mime: String, data: Data)]) { held = _held; super.init() }
	public convenience init(name: Name) { self.init(_held: NSPasteboard.named[name]?.held ?? []) }
	public static func withUniqueName() -> NSPasteboard { NSPasteboard(_held: []) }
	open var changeCount: Int { if held != nil { return changes }; NSApplication.shared._start(); return Int(pk_clip_changes()) }
	open var types: [PasteboardType]? { if let held { return held.flatMap { f in f.mime == "text/uri-list" ? [.fileURL, .URL] : [PasteboardType(NSItemProvider._type(f.mime))] } }; return [.string, .html, .png, .fileURL].filter { data(forType: $0) != nil } }
	@discardableResult open func clearContents() -> Int { if held != nil { held = []; changes += 1; return changes }; NSApplication.shared._start(); pk_clip_clear(); return changeCount }
	@discardableResult open func declareTypes(_ t: [PasteboardType], owner: Any?) -> Int { clearContents() }
	@discardableResult open func setData(_ d: Data?, forType t: PasteboardType) -> Bool {
		if held != nil { if let d { held!.append((t.mime, d)) }; return d != nil }
		NSApplication.shared._start()
		guard let d else { return false }
		d.withUnsafeBytes { pk_clip_add(t.mime, $0.baseAddress, Int64($0.count)) }
		return true
	}
	@discardableResult open func setString(_ s: String, forType t: PasteboardType) -> Bool { setData(Data(s.utf8), forType: t) }
	open func data(forType t: PasteboardType) -> Data? {
		if let held { let m = t.mime; return held.first { $0.mime == m || m.hasPrefix("text/plain") && $0.mime.hasPrefix("text/plain") }?.data }
		NSApplication.shared._start()
		var n: Int64 = 0
		guard let p = pk_clip_get(t.mime, &n) else { return nil }
		defer { pk_free(p) }
		return Data(bytes: p, count: Int(n))
	}
	open func string(forType t: PasteboardType) -> String? { data(forType: t).map { String(decoding: $0, as: UTF8.self) } }
	@discardableResult open func writeObjects(_ all: [NSPasteboardWriting]) -> Bool {
		// Several files go as one list. Programs that only take words get their paths.
		let urls = all.compactMap { $0 as? URL ?? ($0 as? NSURL).map { $0 as URL } }
		if !urls.isEmpty, urls.count == all.count {
			setString(urls.map(\.absoluteString).joined(separator: "\r\n") + "\r\n", forType: .fileURL)
			setString(urls.map { $0.isFileURL ? $0.path : $0.absoluteString }.joined(separator: "\n"), forType: .string)
		} else { for one in all { one._write(to: self) } }
		return !all.isEmpty
	}
	public struct ReadingOptionKey: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let urlReadingFileURLsOnly = ReadingOptionKey(rawValue: "files"), urlReadingContentsConformToTypes = ReadingOptionKey(rawValue: "types") }
	/// What was copied, as objects of the first class that fits.
	open func readObjects(forClasses classes: [AnyClass], options: [ReadingOptionKey: Any]? = nil) -> [Any]? {
		let files = options?[.urlReadingFileURLsOnly] as? Bool == true
		for c in classes {
			if c == NSURL.self, let t = string(forType: .fileURL) {
				let all = t.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }.compactMap { URL(string: String($0)) }.filter { !files || $0.isFileURL }
				if !all.isEmpty { return all }
			}
			if c == NSImage.self, let d = data(forType: .png) ?? data(forType: .tiff), let i = NSImage(data: d) { return [i] }
			if c == NSString.self, let t = string(forType: .string) { return [t] }
		}
		return nil
	}
	open func canReadObject(forClasses classes: [AnyClass], options: [ReadingOptionKey: Any]? = nil) -> Bool { readObjects(forClasses: classes, options: options) != nil }
	open func availableType(from all: [PasteboardType]) -> PasteboardType? { all.first { data(forType: $0) != nil } }
	open func propertyList(forType t: PasteboardType) -> Any? { t == .fileURL ? string(forType: t)?.split(whereSeparator: \.isNewline).first.map(String.init) : string(forType: t) }
	@discardableResult open func setPropertyList(_ v: Any, forType t: PasteboardType) -> Bool { if let all = v as? [String] { return setString(all.joined(separator: "\n"), forType: t) }; return setString("\(v)", forType: t) }
	open var pasteboardItems: [NSPasteboardItem]? {
		// Each file is an item of its own.
		if let all = string(forType: .fileURL)?.split(whereSeparator: \.isNewline).filter({ !$0.hasPrefix("#") }), all.count > 1 { return all.map { a in let i = NSPasteboardItem(); i.setString(String(a), forType: .fileURL); return i } }
		return types?.isEmpty == false ? [NSPasteboardItem(self)] : []
	}
}
open class NSPasteboardItem: NSObject, NSPasteboardWriting {
	private var own: [(NSPasteboard.PasteboardType, Data)] = [], board: NSPasteboard?
	public override init() { super.init() }
	init(_ b: NSPasteboard) { board = b; super.init() }
	open var types: [NSPasteboard.PasteboardType] { board?.types ?? own.map(\.0) }
	@discardableResult open func setData(_ d: Data, forType t: NSPasteboard.PasteboardType) -> Bool { own.append((t, d)); return true }
	@discardableResult open func setString(_ s: String, forType t: NSPasteboard.PasteboardType) -> Bool { setData(Data(s.utf8), forType: t) }
	open func data(forType t: NSPasteboard.PasteboardType) -> Data? { board?.data(forType: t) ?? own.first { $0.0 == t }?.1 }
	open func string(forType t: NSPasteboard.PasteboardType) -> String? { data(forType: t).map { String(decoding: $0, as: UTF8.self) } }
	public func _write(to b: NSPasteboard) { for (t, d) in own { b.setData(d, forType: t) } }
}
extension NSImage: NSPasteboardWriting { public func _write(to b: NSPasteboard) { if let d = tiffRepresentation { b.setData(d, forType: .png) } } }
extension NSString: NSPasteboardWriting { public func _write(to b: NSPasteboard) { b.setString(String(describing: self), forType: .string) } }
extension String: NSPasteboardWriting { public func _write(to b: NSPasteboard) { b.setString(self, forType: .string) } }
extension NSURL: NSPasteboardWriting { public func _write(to b: NSPasteboard) { b.setString((self as URL).absoluteString + "\r\n", forType: .fileURL) } }
extension URL: NSPasteboardWriting { public func _write(to b: NSPasteboard) { b.setString(absoluteString + "\r\n", forType: .fileURL) } }

open class NSAppearance: NSObject, @unchecked Sendable {
	public struct Name: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }
		public static let aqua = Name(rawValue: "NSAppearanceNameAqua"), darkAqua = Name(rawValue: "NSAppearanceNameDarkAqua"), vibrantLight = Name(rawValue: "NSAppearanceNameVibrantLight"), vibrantDark = Name(rawValue: "NSAppearanceNameVibrantDark") }
	public let name: Name
	public init?(named: Name) { name = named }
	open func bestMatch(from all: [Name]) -> Name? {
		let dark = name == .darkAqua || name == .vibrantDark
		return all.first { $0 == name } ?? all.first { ($0 == .darkAqua || $0 == .vibrantDark) == dark }
	}
}
extension NSApplication { public var effectiveAppearance: NSAppearance { NSAppearance(named: _isDark ? .darkAqua : .aqua)! } }
extension NSView { public var effectiveAppearance: NSAppearance { NSApplication.shared.effectiveAppearance } }
extension NSWindow {
	public var effectiveAppearance: NSAppearance { NSApplication.shared.effectiveAppearance }
	/// One program has one look here, so this is the whole app's.
	public var appearance: NSAppearance? { get { NSApplication.shared.appearance } set { NSApplication.shared.appearance = newValue } }
}

extension NSWorkspace {
	private func run(_ words: [String]) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = words; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try? p.run() }
	/// Shows files in Finder.
	public func activateFileViewerSelecting(_ files: [URL]) {
		let list = files.map { "'" + $0.absoluteString.replacingOccurrences(of: "'", with: "%27") + "'" }.joined(separator: ",")
		run(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1", "--object-path", "/org/freedesktop/FileManager1", "--method", "org.freedesktop.FileManager1.ShowItems", "[\(list)]", ""])
	}
	@discardableResult public func selectFile(_ path: String?, inFileViewerRootedAtPath root: String) -> Bool { activateFileViewerSelecting([URL(fileURLWithPath: path ?? root)]); return true }
}

open class NSScreen: NSObject, @unchecked Sendable {
	public let frame: NSRect, visibleFrame: NSRect, backingScaleFactor: CGFloat, localizedName: String
	private init?(number: Int32) {
		NSApplication.shared._start()
		var a = [Double](repeating: 0, count: 4), b = a, s = 1.0
		guard pk_screen(number, &a, &b, &s) else { return nil }
		// Wayland doesn't tell programs how much the menu bar and the Dock take, so the room is what a Mac leaves on this size.
		let bars = b == a && a[3] > 400
		frame = NSRect(x: a[0], y: a[1], width: a[2], height: a[3])
		visibleFrame = bars ? NSRect(x: a[0], y: a[1] + 80, width: a[2], height: a[3] - 80 - 32) : NSRect(x: b[0], y: b[1], width: b[2], height: b[3])
		backingScaleFactor = CGFloat(s); localizedName = "Display \(number + 1)"
	}
	open class var main: NSScreen? { NSScreen(number: -1) }
	open class var screens: [NSScreen] { (0..<max(0, pk_screens())).compactMap { NSScreen(number: $0) } }
}
extension NSWindow { public var screen: NSScreen? { NSScreen.main } }

/// The pointer's shape. It stays until it is set again, or until the pointer is over something with a shape of its own.
open class NSCursor: NSObject {
	let name: String?
	init(_ name: String?) { self.name = name }
	nonisolated(unsafe) private static var stack: [NSCursor] = []
	public nonisolated(unsafe) static let arrow = NSCursor(nil), iBeam = NSCursor("text"), pointingHand = NSCursor("pointer"), openHand = NSCursor("grab"), closedHand = NSCursor("grabbing"), crosshair = NSCursor("crosshair"), operationNotAllowed = NSCursor("not-allowed"), dragCopy = NSCursor("copy"), dragLink = NSCursor("alias"), contextualMenu = NSCursor("context-menu")
	public nonisolated(unsafe) static let resizeLeftRight = NSCursor("col-resize"), resizeUpDown = NSCursor("row-resize"), resizeLeft = NSCursor("w-resize"), resizeRight = NSCursor("e-resize"), resizeUp = NSCursor("n-resize"), resizeDown = NSCursor("s-resize")
	public nonisolated(unsafe) static private(set) var current = arrow
	open func set() {
		NSCursor.current = self
		for w in NSApplication.shared.windows { if let h = w._handle { if let name { pk_window_cursor(h, name) } else { pk_window_cursor(h, nil) } } }
	}
	open func push() { NSCursor.stack.append(NSCursor.current); set() }
	open func pop() { NSCursor.pop() }
	public static func pop() { (stack.popLast() ?? arrow).set() }
	public static func hide() {}
	public static func unhide() {}
}

/// One line of a menu that opens at the pointer or under a button.
public struct _MenuLine {
	public var title: String, key = "", symbol = "", depth = 0, enabled = true, on = false, destructive = false, tint: [Double]? // for a row's swipe
	public var action: () -> Void = {}
	public init(_ title: String) { self.title = title }
}
extension NSWindow {
	/// at: below this part of the content, measured from its top left. nil opens it at the pointer.
	public func _openMenu(_ lines: [_MenuLine], at r: CGRect?) {
		guard let _handle, !lines.isEmpty else { return }
		final class Box { let lines: [_MenuLine]; init(_ l: [_MenuLine]) { lines = l } }
		let box = Unmanaged.passRetained(Box(lines))
		var held: [UnsafeMutablePointer<CChar>] = []
		func keep(_ s: String) -> UnsafePointer<CChar>? { if s.isEmpty { return nil }; let c = strdup(s)!; held.append(c); return UnsafePointer(c) }
		let items = lines.map { l in pk_menu_item(size: MemoryLayout<pk_menu_item>.size, title: keep(l.title.isEmpty ? " " : l.title), key: keep(l.key), symbol: keep(l.symbol), depth: Int32(l.depth), enabled: l.enabled, on: l.on, destructive: l.destructive) }
		pk_menu_open(_handle, items, Int64(items.count), Double(r?.minX ?? -1), Double((r?.maxY ?? 0) + 3), Double(r?.width ?? 0),
			{ p, n in let b = Unmanaged<Box>.fromOpaque(p!).takeUnretainedValue(); if b.lines.indices.contains(Int(n)) { let act = b.lines[Int(n)].action; DispatchQueue.main.async { act() } } },
			{ p in Unmanaged<Box>.fromOpaque(p!).release() }, box.toOpaque())
		for c in held { free(c) }
	}
	public func _redraw(_ r: CGRect) { if let _handle { pk_window_redraw_part(_handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)) } }
	public func _lights(_ p: CGPoint) { if let _handle { pk_window_lights(_handle, Double(p.x), Double(p.y)) } }
	/// Calls on every picture that the screen shows, until it says false.
	public func _frames(_ id: Int, _ call: @escaping () -> Bool) -> Bool {
		guard let _handle else { return false }
		final class Frame { let call: () -> Bool; init(_ c: @escaping () -> Bool) { call = c } }
		pk_window_animate(_handle, Int64(id), { p, _ in
			let f = Unmanaged<Frame>.fromOpaque(p!)
			if f.takeUnretainedValue().call() { return true }
			f.release(); return false
		}, Unmanaged.passRetained(Frame(call)).toOpaque())
		return true
	}
	public func _move() { if let _handle { pk_window_drag(_handle) } }
	/// Starts to drag something to other windows, while the pointer is held down.
	public func _drag(_ p: NSItemProvider, picture look: NSImage? = nil, hot: CGPoint = .zero, done: @escaping (Bool) -> Void = { _ in }) -> Bool {
		guard let _handle else { return false }
		let forms = p._forms.compactMap { f in f.data().map { (f.type, $0 as NSData) } }
		if forms.isEmpty { return false }
		final class Done { let call: (Bool) -> Void; init(_ c: @escaping (Bool) -> Void) { call = c } }
		let names = forms.map { UnsafePointer<CChar>(strdup($0.0)) }
		defer { for n in names { free(UnsafeMutablePointer(mutating: n)) } }
		// The picture that goes along: the given one, or a small one of a file that is a picture.
		let fine = max(1, NSScreen.main?.backingScaleFactor ?? 1), shown = look?._pixels(fine)
		let picture = shown != nil ? nil : p._url.flatMap { u in u.isFileURL && ["png", "jpg", "jpeg", "gif", "webp"].contains(u.pathExtension.lowercased()) ? pk_image_file(u.path) : nil }
		defer { if let picture { pk_image_free(picture) } }
		return withExtendedLifetime(forms) { pk_drag(_handle, names, forms.map { UnsafeRawPointer($0.1.bytes) }, forms.map { Int64($0.1.length) }, Int64(forms.count), shown?._handle ?? picture, shown.map { max(1, Double($0.width) / Double(look!.size.width)) } ?? 0, Double(hot.x), Double(hot.y), { d, taken in Unmanaged<Done>.fromOpaque(d!).takeRetainedValue().call(taken) }, Unmanaged.passRetained(Done(done)).toOpaque()) }
	}
	func _dropped(_ phase: Int32, _ p: CGPoint, _ types: String, _ bytes: Data?) -> Bool {
		guard let root = _root else { return false }
		let names = types.split(separator: "\n").map(String.init)
		// One provider for each file of a list.
		func files(_ b: Data) -> [NSItemProvider] { String(decoding: b, as: UTF8.self).split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }.compactMap { URL(string: String($0)) }.map { NSItemProvider(object: $0) } }
		let items: [NSItemProvider]
		if phase == 0 || phase == 3 { items = names.flatMap { n in n == "text/uri-list" && bytes != nil ? files(bytes!) : [NSItemProvider(_type: n, _data: Data())] } } // bytes: the files, as soon as they are known
		else { items = bytes.map { b in names.first == "text/uri-list" ? files(b) : [NSItemProvider(_type: names.first ?? "", _data: b)] } ?? [] }
		var v = phase == 1 ? nil : root._hit(p)
		while let s = v, s._dropping == nil { v = s.superview }
		if phase != 3 {
			if let old = _dropView, old !== v { _ = old._dropping?(1, .zero, []) }
			_dropView = phase == 0 ? v : nil
		}
		guard let v else { return false }
		let o = v._origin()
		return v._dropping!(phase, v._own(CGPoint(x: p.x - o.x, y: p.y - o.y)), items)
	}
	public func _help(_ text: String?) { if let _handle { if let text { pk_window_help(_handle, text) } else { pk_window_help(_handle, nil) } } }
	public func _cursor(_ name: String?) { if let _handle { if let name { pk_window_cursor(_handle, name) } else { pk_window_cursor(_handle, nil) } } }
}
extension NSImage {
	/// The part of its box that a symbol fills, from 0 to 1.
	public var _symbolName: String? { symbol }
	public var _bounds: CGRect {
		guard let symbol, let h = pk_image_symbol(symbol, 16) else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
		var b = [0.0, 0, 1, 1]; pk_image_bounds(h, &b); pk_image_free(h)
		return CGRect(x: b[0], y: b[1], width: b[2] - b[0], height: b[3] - b[1])
	}
}
/// The size that a control wants.
public func _controlNatural(_ c: _NativeControl) -> CGSize {
	NSApplication.shared.finishLaunching()
	var w = 0.0, h = 0.0
	c.title.withCString { title in c.symbol.withCString { symbol in
		var p = pk_control(); p.size = MemoryLayout<pk_control>.size; p.kind = c.kind; p.title = title; p.symbol = c.symbol.isEmpty ? nil : symbol; p.scale = c.scale; p.pulldown = c.pulldown
		pk_control_measure(&p, &w, &h)
	} }
	return CGSize(width: w, height: h)
}
extension NSView {
	/// Where its top left corner is in the window, from the window's top left.
	public var _originInWindow: CGPoint { _origin() }
}
extension NSApplication {
	/// A menu of the menu bar. The same title again replaces what is in it.
	public func _setMenu(_ title: String, _ lines: [_MenuLine], _ chosen: @escaping (Int) -> Void) {
		finishLaunching()
		final class Box { let call: (Int) -> Void; init(_ c: @escaping (Int) -> Void) { call = c } }
		var held: [UnsafeMutablePointer<CChar>] = []
		func keep(_ s: String) -> UnsafePointer<CChar>? { if s.isEmpty { return nil }; let c = strdup(s)!; held.append(c); return UnsafePointer(c) }
		let items = lines.map { l in pk_menu_item(size: MemoryLayout<pk_menu_item>.size, title: keep(l.title.isEmpty ? " " : l.title), key: keep(l.key), symbol: keep(l.symbol), depth: Int32(l.depth), enabled: l.enabled, on: l.on, destructive: l.destructive) }
		pk_menu_set(title, items, Int64(items.count), { p, n in let b = Unmanaged<Box>.fromOpaque(p!).takeUnretainedValue(); DispatchQueue.main.async { b.call(Int(n)) } }, { p in Unmanaged<Box>.fromOpaque(p!).release() }, Unmanaged.passRetained(Box(chosen)).toOpaque())
		for c in held { free(c) }
	}
}
