// Pictures: from files, symbols, bitmaps and the app's own drawing.
import CoreGraphics
import CPacific
import Foundation
import Synchronization

open class NSImageRep: NSObject {
	open var size = NSSize.zero, pixelsWide = 0, pixelsHigh = 0, hasAlpha = true, bitsPerSample = 8
	open func draw(in r: NSRect) -> Bool { false }
}
open class NSBitmapImageRep: NSImageRep, @unchecked Sendable {
	public enum FileType: UInt, Sendable { case tiff, bmp, gif, jpeg, png, jpeg2000 }
	public struct PropertyKey: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let compressionFactor = Self(rawValue: "factor"), compressionMethod = Self(rawValue: "method"), interlaced = Self(rawValue: "interlaced"), progressive = Self(rawValue: "progressive"), fallbackBackgroundColor = Self(rawValue: "back") }
	private var made: CGImage?, canvas: CGContext?
	open var cgImage: CGImage? { if let canvas { made = canvas.makeImage() }; return made }
	public init(cgImage: CGImage) { made = cgImage; super.init(); pixelsWide = cgImage.width; pixelsHigh = cgImage.height; size = NSSize(width: cgImage.width, height: cgImage.height) }
	public convenience init?(data: Data) { guard let i = CGImage._read(data) else { return nil }; self.init(cgImage: i) }
	public init?(bitmapDataPlanes: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, pixelsWide w: Int, pixelsHigh h: Int, bitsPerSample: Int, samplesPerPixel: Int, hasAlpha: Bool, isPlanar: Bool, colorSpaceName: NSColorSpaceName, bytesPerRow: Int, bitsPerPixel: Int) {
		guard let c = CGContext(data: bitmapDataPlanes?.pointee.map { UnsafeMutableRawPointer($0) }, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
		canvas = c; super.init(); pixelsWide = w; pixelsHigh = h; size = NSSize(width: w, height: h)
	}
	init(_ c: CGContext, _ s: NSSize) { canvas = c; super.init(); pixelsWide = c.width; pixelsHigh = c.height; size = s }
	var _canvasContext: CGContext? { canvas }
	func _context() -> CGContext? {
		guard let canvas else { return nil }
		// Its units are the points of the size that was set.
		let x = CGFloat(pixelsWide) / max(size.width, 1), y = CGFloat(pixelsHigh) / max(size.height, 1)
		if x != 1 || y != 1 { canvas.scaleBy(x: x, y: y) }
		return canvas
	}
	open var bitmapData: UnsafeMutablePointer<UInt8>? { canvas?.data?.assumingMemoryBound(to: UInt8.self) }
	open var bytesPerRow: Int { pixelsWide * 4 }
	open var samplesPerPixel: Int { 4 }
	open func colorAt(x: Int, y: Int) -> NSColor? {
		guard let i = cgImage?.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
		let p = i._pixels.map { CGFloat($0) / 255 }; return NSColor(srgbRed: p[0], green: p[1], blue: p[2], alpha: p[3])
	}
	open func representation(using type: FileType, properties: [PropertyKey: Any] = [:]) -> Data? {
		let q = (properties[.compressionFactor] as? NSNumber)?.doubleValue ?? (properties[.compressionFactor] as? Double) ?? (properties[.compressionFactor] as? CGFloat).map(Double.init) ?? 0.9
		return cgImage?._encoded([.tiff: "tiff", .bmp: "bmp", .jpeg: "jpeg"][type] ?? "png", q)
	}
	open var tiffRepresentation: Data? { representation(using: .tiff) ?? representation(using: .png) }
	open override func draw(in r: NSRect) -> Bool { guard let c = NSGraphicsContext.current?.cgContext, let i = cgImage else { return false }; c.draw(i, in: r); return true }
}
public struct NSColorSpaceName: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let deviceRGB = Self(rawValue: "NSDeviceRGBColorSpace"), calibratedRGB = Self(rawValue: "NSCalibratedRGBColorSpace"), deviceWhite = Self(rawValue: "NSDeviceWhiteColorSpace"), calibratedWhite = Self(rawValue: "NSCalibratedWhiteColorSpace") }

/// Views are made anew all the time, and with them the `NSImage(contentsOfFile:)` in their first values. A file that is still shown
/// somewhere and didn't change isn't read again.
private struct _Known { weak var image: CGImage?; let mark: [Int] }
private let _known = Mutex<[String: _Known]>([:])
private func _imageFile(_ path: String) -> CGImage? {
	var s = stat()
	guard stat(path, &s) == 0 else { return nil }
	let mark = [Int(s.st_dev), Int(s.st_ino), Int(s.st_size), Int(s.st_mtim.tv_sec), Int(s.st_mtim.tv_nsec)]
	if let i = _known.withLock({ k in k[path].flatMap { $0.mark == mark ? $0.image : nil } }) { return i }
	guard let i = CGImage(_handle: pk_image_file(path)) else { return nil }
	_known.withLock { k in if k.count > 500 { k = k.filter { $0.value.image != nil } }; k[path] = _Known(image: i, mark: mark) }
	return i
}

open class NSImage: NSObject, @unchecked Sendable {
	public typealias Name = String
	public enum ResizingMode: Int, Sendable { case tile, stretch }
	public struct SymbolConfiguration: Sendable {
		let points: CGFloat; var colors: [NSColor] = []
		public init(pointSize: CGFloat, weight: NSFont.Weight) { points = pointSize }
		public init(pointSize: CGFloat, weight: NSFont.Weight, scale: NSImage.SymbolScale) { points = pointSize * (scale == .small ? 0.8 : scale == .large ? 1.27 : 1) }
		public init(scale: NSImage.SymbolScale) { points = scale == .small ? 12 : scale == .large ? 20 : 16 }
		public init(paletteColors: [NSColor]) { points = 16; colors = paletteColors }
		public init(hierarchicalColor: NSColor) { points = 16; colors = [hierarchicalColor] }
		public func applying(_ o: SymbolConfiguration) -> SymbolConfiguration { var c = o.points == 16 ? self : o; c.colors = o.colors.isEmpty ? colors : o.colors; return c }
	}
	public enum SymbolScale: Int, Sendable { case small = 1, medium, large }
	open var size: NSSize, isTemplate = false, accessibilityDescription: String?, resizingMode = ResizingMode.stretch, capInsets = NSEdgeInsets(), cacheMode = 0
	var symbol: String?, picture: CGImage?, ink: NSColor?
	public var _hard = false // pixels keep hard edges when they grow, as pixel art wants it
	private var own: ((NSRect) -> Bool)?, flipped = false, focus: CGContext?, fine: CGFloat = 1
	public init(size: NSSize) { self.size = size }
	public override convenience init() { self.init(size: .zero) }
	public init(cgImage: CGImage, size: NSSize) { picture = cgImage; self.size = size.width > 0 && size.height > 0 ? size : NSSize(width: cgImage.width, height: cgImage.height) }
	/// An image that the app draws each time, as sharp as the place where it goes.
	public init(size: NSSize, flipped: Bool, drawingHandler: @escaping (NSRect) -> Bool) { self.size = size; own = drawingHandler; self.flipped = flipped }
	public init?(contentsOfFile path: String) {
		guard let p = _imageFile(path) else { return nil }
		// name@2x.png has two pixels for a point.
		let fine: CGFloat = path.contains("@3x.") ? 3 : path.contains("@2x.") ? 2 : 1
		picture = p; size = NSSize(width: CGFloat(p.width) / fine, height: CGFloat(p.height) / fine)
	}
	public convenience init?(contentsOf url: URL) { if url.isFileURL { self.init(contentsOfFile: url.path) } else if let d = try? Data(contentsOf: url) { self.init(data: d) } else { return nil } }
	public convenience init?(byReferencingFile path: String) { self.init(contentsOfFile: path) }
	public convenience init(byReferencing url: URL) { if let i = NSImage(contentsOf: url) { self.init(size: i.size); picture = i.picture } else { self.init(size: .zero) } }
	public convenience init?(pasteboard: NSPasteboard) { guard let d = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return nil }; self.init(data: d) }
	public init?(data: Data) {
		guard let p = CGImage._read(data) else { return nil }
		picture = p; size = NSSize(width: p.width, height: p.height)
	}
	public init?(systemSymbolName name: String, accessibilityDescription d: String?) {
		guard let h = pk_image_symbol(name, 16) else { return nil }
		pk_image_free(h)
		symbol = name; size = NSSize(width: 16, height: 16); accessibilityDescription = d; super.init(); isTemplate = true
	}
	public convenience init?(systemSymbolName name: String, variableValue: Double, accessibilityDescription d: String?) { self.init(systemSymbolName: name, accessibilityDescription: d) }
	public convenience init?(named name: String) {
		if let path = ["png", "jpg", "jpeg", "svg", "tiff", "gif", "pdf"].lazy.compactMap({ e in Bundle.main.path(forResource: name + "@2x", ofType: e) ?? Bundle.main.path(forResource: name, ofType: e) }).first { self.init(contentsOfFile: path) } else { self.init(systemSymbolName: name, accessibilityDescription: nil); if symbol == nil { return nil } }
	}
	public convenience init(resource: ImageResource) { self.init(size: .zero); if let i = NSImage(named: resource._name) { picture = i.picture; size = i.size; symbol = i.symbol } }
	open func withSymbolConfiguration(_ c: SymbolConfiguration) -> NSImage? { let i = NSImage(size: NSSize(width: c.points, height: c.points)); i.symbol = symbol; i.picture = picture; i.isTemplate = isTemplate; i.ink = c.colors.first ?? ink; return i }
	open override func copy() -> Any { let i = NSImage(size: size); i.symbol = symbol; i.picture = picture; i.own = own; i.flipped = flipped; i.isTemplate = isTemplate; i._hard = _hard; i.ink = ink; i.accessibilityDescription = accessibilityDescription; return i }
	open var isValid: Bool { symbol != nil || own != nil || picture != nil }
	open var representations: [NSImageRep] { _pixels(1).map { let r = NSBitmapImageRep(cgImage: $0); r.size = size; return [r] } ?? [] }
	open func addRepresentation(_ r: NSImageRep) { if let i = (r as? NSBitmapImageRep)?.cgImage { picture = i; if size == .zero { size = r.size } } }
	open func addRepresentations(_ all: [NSImageRep]) { for r in all { addRepresentation(r) } }
	open func bestRepresentation(for r: NSRect, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> NSImageRep? { representations.first }
	open func recache() {}
	/// What it looks like as pixels, so many of them for a point.
	func _pixels(_ scale: CGFloat) -> CGImage? {
		if let picture { return picture }
		guard size.width > 0, size.height > 0, let c = CGContext(_points: size, scale: scale) else { return nil }
		_in(c) { _draw(NSRect(origin: .zero, size: size), nil) }
		return c.makeImage()
	}
	private func _in(_ c: CGContext, _ body: () -> Void) { let was = NSGraphicsContext.current; NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: !c._up); body(); NSGraphicsContext.current = was }
	open func cgImage(forProposedRect r: UnsafeMutablePointer<NSRect>?, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> CGImage? { _pixels(max(1, NSScreen.main?.backingScaleFactor ?? 1)) }
	open var tiffRepresentation: Data? { _pixels(max(1, NSScreen.main?.backingScaleFactor ?? 1)).flatMap { $0._encoded("tiff") ?? $0._encoded("png") } }
	open func tiffRepresentation(using: Int, factor: Float) -> Data? { tiffRepresentation }

	open func lockFocus() { lockFocusFlipped(false) }
	open func lockFocusFlipped(_ flipped: Bool) {
		fine = max(1, NSScreen.main?.backingScaleFactor ?? 1)
		guard let c = CGContext(_points: size, scale: fine) else { return }
		let before = picture; focus = c
		if let before { c.draw(before, in: CGRect(origin: .zero, size: size)) }
		if !flipped { c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1); c._up = true }
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: flipped)
	}
	open func unlockFocus() { guard let c = focus else { return }; picture = c.makeImage(); focus = nil; NSGraphicsContext.current = nil; NSGraphicsContext.restoreGraphicsState() }

	open func draw(in r: NSRect) { _draw(r, nil) }
	open func draw(in r: NSRect, from: NSRect, operation: NSCompositingOperation, fraction: CGFloat) { draw(in: r, from: from, operation: operation, fraction: fraction, respectFlipped: true, hints: nil) }
	open func draw(at p: NSPoint, from: NSRect, operation: NSCompositingOperation, fraction: CGFloat) { draw(in: NSRect(origin: p, size: from.isEmpty ? size : from.size), from: from, operation: operation, fraction: fraction, respectFlipped: true, hints: nil) }
	open func draw(in r: NSRect, from: NSRect, operation: NSCompositingOperation, fraction: CGFloat, respectFlipped: Bool = true, hints: [NSImageRep.HintKey: Any]? = nil) {
		guard let c = NSGraphicsContext.current?.cgContext, fraction > 0 else { return }
		let part = !from.isEmpty && from != NSRect(origin: .zero, size: size)
		if fraction >= 1, !part { _draw(r, nil); return }
		c.saveGState()
		if fraction < 1 { c.setAlpha(fraction) }
		if part, let whole = _pixels(1) {
			let x = CGFloat(whole.width) / size.width, y = CGFloat(whole.height) / size.height
			if let i = whole.cropping(to: CGRect(x: from.minX * x, y: (size.height - from.maxY) * y, width: from.width * x, height: from.height * y)) { c.draw(i, in: r) }
		} else { _draw(r, nil) }
		c.restoreGState()
	}
	public func _draw(_ r: NSRect, _ tint: [Double]?) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		if let symbol, let h = pk_image_symbol(symbol, Double(r.width)) {
			let color = (ink ?? NSColor.labelColor).make()
			c._upright(r) { pk_image_draw(h, c._handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height), tint ?? [Double(color.0), Double(color.1), Double(color.2), Double(color.3)]) }
			pk_image_free(h)
		} else if let picture {
			let was = c.interpolationQuality
			if _hard { c.interpolationQuality = .none }
			defer { c.interpolationQuality = was }
			if let tint { // a template is only a shape: its colour comes from where it stands
				c.draw(picture._tinted(tint), in: r)
			} else { c.draw(picture, in: r) }
		} else if let own {
			c.saveGState()
			let up = c._up
			c.translateBy(x: r.minX, y: r.minY); c.scaleBy(x: r.width / max(size.width, 1), y: r.height / max(size.height, 1))
			if flipped == up { c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1); c._up = !up }
			_in(c) { _ = own(NSRect(origin: .zero, size: size)) }
			c._up = up
			c.restoreGState()
		}
	}
}
extension NSImageRep { public struct HintKey: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let interpolation = Self(rawValue: "interpolation"), ctm = Self(rawValue: "ctm") } }
extension CGImage {
	private struct Key: Hashable { let image: ObjectIdentifier, r: UInt8, g: UInt8, b: UInt8, a: UInt8 }
	nonisolated(unsafe) private static var made: [Key: (CGImage, CGImage)] = [:]
	func _tinted(_ t: [Double]) -> CGImage {
		func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
		let k = Key(image: ObjectIdentifier(self), r: byte(t[0]), g: byte(t[1]), b: byte(t[2]), a: byte(t[3]))
		if let done = CGImage.made[k] { return done.1 }
		var p = _pixels
		for n in stride(from: 0, to: p.count, by: 4) { p[n] = k.r; p[n + 1] = k.g; p[n + 2] = k.b; p[n + 3] = UInt8(Int(p[n + 3]) * Int(k.a) / 255) }
		guard let i = CGImage(_handle: pk_image_pixels(p, Int32(width), Int32(height), Int64(width * 4), false)) else { return self }
		if CGImage.made.count > 64 { CGImage.made.removeAll() }
		CGImage.made[k] = (self, i)
		return i
	}
}
extension Bundle {
	public func image(forResource name: String) -> NSImage? { ["png", "jpg", "jpeg", "svg", "tiff"].lazy.compactMap { self.path(forResource: name, ofType: $0) }.first.flatMap { NSImage(contentsOfFile: $0) } }
}
extension NSView {
	/// A view's own drawing as a picture, with the controls that lie in it.
	open func _snapshot(_ r: NSRect) -> NSBitmapImageRep? {
		let scale = max(1, NSScreen.main?.backingScaleFactor ?? 1)
		guard r.width > 0, r.height > 0, let c = CGContext(_points: r.size, scale: scale) else { return nil }
		return NSBitmapImageRep(c, r.size)
	}
}
