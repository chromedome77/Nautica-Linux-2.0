// Drag and drop as AppKit has it: views that take what is dropped, and drags that begin in a view.
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

public struct NSDragOperation: OptionSet, Sendable {
	public let rawValue: UInt
	public init(rawValue: UInt) { self.rawValue = rawValue }
	public static let copy = NSDragOperation(rawValue: 1), link = NSDragOperation(rawValue: 2), generic = NSDragOperation(rawValue: 4), `private` = NSDragOperation(rawValue: 8), move = NSDragOperation(rawValue: 16), delete = NSDragOperation(rawValue: 32), every = NSDragOperation(rawValue: .max)
}
public enum NSDraggingContext: Int, Sendable { case outsideApplication, withinApplication }
public enum NSDraggingFormation: Int, Sendable { case `default`, none, pile, list, stack }

@MainActor @preconcurrency public protocol NSDraggingInfo: AnyObject {
	var draggingDestinationWindow: NSWindow? { get }
	var draggingSourceOperationMask: NSDragOperation { get }
	var draggingLocation: NSPoint { get }
	var draggedImageLocation: NSPoint { get }
	var draggingPasteboard: NSPasteboard { get }
	var draggingSource: Any? { get }
	var draggingSequenceNumber: Int { get }
	var draggingFormation: NSDraggingFormation { get set }
	var animatesToDestination: Bool { get set }
	var numberOfValidItemsForDrop: Int { get set }
}
/// What hangs on the pointer above a view.
final class _Dragged: NSObject, NSDraggingInfo {
	weak var draggingDestinationWindow: NSWindow?
	var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic, .link], draggingLocation = NSPoint.zero, draggingPasteboard = NSPasteboard(_held: [])
	var draggedImageLocation: NSPoint { draggingLocation }
	var draggingSource: Any? { _Dragged.source }
	let draggingSequenceNumber: Int
	var draggingFormation = NSDraggingFormation.default, animatesToDestination = false, numberOfValidItemsForDrop = 1, operation: NSDragOperation = []
	nonisolated(unsafe) static var count = 0, source: Any?
	override init() { _Dragged.count += 1; draggingSequenceNumber = _Dragged.count; super.init() }
	func hold(_ items: [NSItemProvider]) {
		// Several files are one list, as on the clipboard.
		let urls = items.compactMap(\._url), b = NSPasteboard(_held: [])
		if !urls.isEmpty { b.setString(urls.map(\.absoluteString).joined(separator: "\r\n") + "\r\n", forType: .fileURL) }
		for i in items where i._url == nil { for f in i._forms { b.held?.append((f.type, f.data() ?? Data())) } }
		draggingPasteboard = b
		numberOfValidItemsForDrop = max(1, urls.count)
	}
}
extension NSView {
	public var registeredDraggedTypes: [NSPasteboard.PasteboardType] { _takes }
	public func unregisterDraggedTypes() { _takes = []; _dropping = nil }
	public func registerForDraggedTypes(_ types: [NSPasteboard.PasteboardType]) {
		_takes += types.filter { !_takes.contains($0) }
		_dropping = { [weak self] phase, p, items in
			guard let self else { return false }
			if phase == 1 { if let s = _session { draggingExited(s); draggingEnded(s) }; _session = nil; return false }
			let fits = items.contains { i in self._takes.contains { i.hasItemConformingToTypeIdentifier($0._identifier) } }
			if phase == 3 { return fits && _session?.operation.isEmpty != true }
			guard fits else { if let s = _session { draggingExited(s) }; _session = nil; return false }
			let s = _session ?? _Dragged(), fresh = _session == nil
			_session = s
			s.draggingDestinationWindow = window; s.draggingLocation = convert(p, to: nil); s.hold(items)
			if fresh { s.operation = draggingEntered(s) } else if phase == 0 { s.operation = draggingUpdated(s) }
			if phase == 0 { return !s.operation.isEmpty }
			defer { _session = nil; draggingEnded(s) }
			guard !s.operation.isEmpty, prepareForDragOperation(s), performDragOperation(s) else { return false }
			concludeDragOperation(s)
			return true
		}
	}
}
extension NSWindow {
	public func registerForDraggedTypes(_ types: [NSPasteboard.PasteboardType]) { contentView?.registerForDraggedTypes(types) }
	public func unregisterDraggedTypes() { contentView?.unregisterDraggedTypes() }
	public var mouseLocationOutsideOfEventStream: NSPoint { NSApplication.shared.currentEvent?.locationInWindow ?? .zero }
}
extension NSPasteboard.PasteboardType { var _identifier: String { rawValue == "NSStringPboardType" ? "public.utf8-plain-text" : rawValue == "NSFilenamesPboardType" ? "public.file-url" : rawValue } }

// ---- a drag that begins here
@MainActor @preconcurrency public protocol NSDraggingSource: AnyObject {
	func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation
	func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint)
	func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint)
	func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation)
	func ignoreModifierKeys(for session: NSDraggingSession) -> Bool
}
extension NSDraggingSource {
	public func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {}
	public func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {}
	public func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {}
	public func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { false }
}
@MainActor @preconcurrency open class NSDraggingSession: NSObject {
	public internal(set) var draggingPasteboard = NSPasteboard(_held: []), draggingSequenceNumber = 0, draggingLocation = NSPoint.zero
	open var draggingFormation = NSDraggingFormation.default, animatesToStartingPositionsOnCancelOrFail = true, draggingLeaderIndex = 0
}
open class NSDraggingImageComponent: NSObject {
	public struct Key: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let icon = Key(rawValue: "icon"), label = Key(rawValue: "label") }
	open var key: Key, contents: Any?, frame = NSRect.zero
	public init(key: Key) { self.key = key }
}
open class NSDraggingItem: NSObject {
	public let item: Any
	open var draggingFrame = NSRect.zero, imageComponentsProvider: (() -> [NSDraggingImageComponent])?
	var contents: Any?
	public init(pasteboardWriter: NSPasteboardWriting) { item = pasteboardWriter }
	open func setDraggingFrame(_ f: NSRect, contents c: Any?) { draggingFrame = f; contents = c }
	open var imageComponents: [NSDraggingImageComponent]? { imageComponentsProvider?() }
	fileprivate var image: NSImage? { contents as? NSImage ?? imageComponents?.lazy.compactMap { $0.contents as? NSImage }.first }
}
extension NSView {
	@discardableResult public func beginDraggingSession(with items: [NSDraggingItem], event: NSEvent, source: NSDraggingSource) -> NSDraggingSession {
		let s = NSDraggingSession(), b = s.draggingPasteboard, p = NSItemProvider()
		b.writeObjects(items.compactMap { $0.item as? NSPasteboardWriting })
		for f in b.held ?? [] { p._add(f.mime.hasPrefix("text/plain") ? "text/plain;charset=utf-8" : f.mime) { f.data } }
		let place = window.map { w in { (q: NSPoint) in NSPoint(x: w.frame.minX + q.x, y: w.frame.minY + q.y) } } ?? { $0 }, at = event.locationInWindow
		s.draggingLocation = place(at)
		guard !source.draggingSession(s, sourceOperationMaskFor: .outsideApplication).isEmpty || !source.draggingSession(s, sourceOperationMaskFor: .withinApplication).isEmpty, let window else { return s }
		// The picture stays under the pointer where it was taken.
		let first = items.first { $0.image != nil }, r = first?.draggingFrame ?? .zero, q = convert(at, from: nil)
		var picture = first?.image
		if let i = picture, r.width > 0, r.height > 0, i.size != r.size { picture = NSImage(size: r.size, flipped: false) { b in i.draw(in: b); return true } }
		let hot = CGPoint(x: min(max(0, q.x - r.minX), r.width), y: min(max(0, isFlipped ? q.y - r.minY : r.maxY - q.y), r.height))
		source.draggingSession(s, willBeginAt: s.draggingLocation)
		_Dragged.source = source
		if !window._drag(p, picture: picture, hot: hot, done: { taken in
			_Dragged.source = nil
			source.draggingSession(s, endedAt: place(window.mouseLocationOutsideOfEventStream), operation: taken ? .copy : [])
		}) { _Dragged.source = nil }
		return s
	}
}
