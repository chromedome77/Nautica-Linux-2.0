// Pictures in memory: their pixels, and contexts that draw into them.
import CPacific
import Foundation

public struct CGColorSpaceModel: RawRepresentable, Equatable, Sendable { public let rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }; public static let unknown = Self(rawValue: -1), monochrome = Self(rawValue: 0), rgb = Self(rawValue: 1), cmyk = Self(rawValue: 2), lab = Self(rawValue: 3) }
public final class CGColorSpace: @unchecked Sendable, Equatable {
	public static let sRGB = "kCGColorSpaceSRGB", displayP3 = "kCGColorSpaceDisplayP3", extendedSRGB = "kCGColorSpaceExtendedSRGB", linearSRGB = "kCGColorSpaceLinearSRGB", extendedLinearSRGB = "kCGColorSpaceExtendedLinearSRGB", genericGrayGamma2_2 = "kCGColorSpaceGenericGrayGamma2_2", genericRGBLinear = "kCGColorSpaceGenericRGBLinear", adobeRGB1998 = "kCGColorSpaceAdobeRGB1998", linearGray = "kCGColorSpaceLinearGray"
	public let name: String?
	public init?(name: String) { self.name = name }
	init(_ n: String) { name = n }
	public var model: CGColorSpaceModel { name?.contains("Gray") == true ? .monochrome : .rgb }
	public var numberOfComponents: Int { model == .monochrome ? 1 : 3 }
	public static func == (a: CGColorSpace, b: CGColorSpace) -> Bool { a.name == b.name }
}
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace(CGColorSpace.sRGB) }
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { CGColorSpace(CGColorSpace.genericGrayGamma2_2) }
public enum CGImageAlphaInfo: UInt32, Sendable { case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly }
public enum CGImageByteOrderInfo: UInt32, Sendable { case orderMask = 0x7000, orderDefault = 0, order16Little = 0x1000, order32Little = 0x2000, order16Big = 0x3000, order32Big = 0x4000 }
public struct CGBitmapInfo: OptionSet, Sendable {
	public let rawValue: UInt32
	public init(rawValue: UInt32) { self.rawValue = rawValue }
	public static let alphaInfoMask = CGBitmapInfo(rawValue: 0x1F), floatComponents = CGBitmapInfo(rawValue: 0x100), byteOrderMask = CGBitmapInfo(rawValue: 0x7000), byteOrder16Little = CGBitmapInfo(rawValue: 0x1000), byteOrder32Little = CGBitmapInfo(rawValue: 0x2000), byteOrder16Big = CGBitmapInfo(rawValue: 0x3000), byteOrder32Big = CGBitmapInfo(rawValue: 0x4000)
}
public enum CGInterpolationQuality: Int32, Sendable { case `default`, none, low, high, medium }
public enum CGColorRenderingIntent: Int32, Sendable { case defaultIntent, absoluteColorimetric, relativeColorimetric, perceptual, saturation }

/// How the four bytes of a pixel lie in the app's memory: what is at each place is red, green, blue or alpha.
struct _Bytes: @unchecked Sendable {
	var order: (Int, Int, Int, Int), premultiplied: Bool, alpha: Bool, grey = false
	init(_ info: UInt32, components: Int) {
		let a = CGImageAlphaInfo(rawValue: info & 0x1F) ?? .none, little = info & 0x7000 == 0x2000
		alpha = ![.none, .noneSkipLast, .noneSkipFirst].contains(a); premultiplied = a == .premultipliedLast || a == .premultipliedFirst; grey = components == 1
		let first = a == .premultipliedFirst || a == .first || a == .noneSkipFirst
		// Where red, green, blue and alpha are.
		order = first ? (little ? (2, 1, 0, 3) : (1, 2, 3, 0)) : (little ? (3, 2, 1, 0) : (0, 1, 2, 3))
	}
	var plain: Bool { order == (0, 1, 2, 3) && !grey }
}

/// A picture. Drawing and AppKit's NSImage share it.
public final class CGImage: @unchecked Sendable, Hashable {
	public let _handle: OpaquePointer, width, height: Int
	public init?(_handle h: OpaquePointer?) {
		guard let h else { return nil }
		var w = 0.0, t = 0.0
		pk_image_size(h, &w, &t)
		_handle = h; width = Int(w); height = Int(t)
	}
	public convenience init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool, intent: CGColorRenderingIntent) {
		guard let d = provider.data as Data?, bitsPerComponent == 8, d.count >= bytesPerRow * (height - 1) + width * bitsPerPixel / 8 else { return nil }
		let k = _Bytes(bitmapInfo.rawValue, components: bitsPerPixel == 8 ? 1 : 3), step = bitsPerPixel / 8
		var out = [UInt8](repeating: 255, count: width * height * 4)
		d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
			for y in 0..<height { for x in 0..<width {
				let i = y * bytesPerRow + x * step, o = (y * width + x) * 4
				if k.grey { out[o] = p[i]; out[o + 1] = p[i]; out[o + 2] = p[i]; continue }
				out[o] = p[i + k.order.0]; out[o + 1] = p[i + k.order.1]; out[o + 2] = p[i + k.order.2]; if k.alpha, step == 4 { out[o + 3] = p[i + k.order.3] }
			} }
		}
		self.init(_handle: pk_image_pixels(out, Int32(width), Int32(height), Int64(width * 4), k.premultiplied))
	}
	deinit { pk_image_free(_handle) }
	public static func == (a: CGImage, b: CGImage) -> Bool { a === b }
	public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
	public var bitsPerComponent: Int { 8 }
	public var bitsPerPixel: Int { 32 }
	public var bytesPerRow: Int { width * 4 }
	public var colorSpace: CGColorSpace? { CGColorSpaceCreateDeviceRGB() }
	public var alphaInfo: CGImageAlphaInfo { .last }
	public var bitmapInfo: CGBitmapInfo { CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue) }
	/// Red, green, blue and alpha of every pixel, from the top left.
	public var _pixels: [UInt8] { var all = [UInt8](repeating: 0, count: width * height * 4); pk_image_read(_handle, &all); return all }
	public var dataProvider: CGDataProvider? { CGDataProvider(data: Data(_pixels)) }
	public func cropping(to r: CGRect) -> CGImage? { CGImage(_handle: pk_image_part(_handle, Int32(r.minX.rounded(.down)), Int32(r.minY.rounded(.down)), Int32(r.width.rounded(.up)), Int32(r.height.rounded(.up)))) }
	public func _sized(_ w: Int, _ h: Int) -> CGImage? { CGImage(_handle: pk_image_sized(_handle, Int32(w), Int32(h))) }
	public func _encoded(_ type: String, _ quality: Double = 0.9) -> Data? { var n: Int64 = 0; guard let p = pk_image_encode(_handle, type, quality, &n) else { return nil }; defer { pk_free(p) }; return Data(bytes: p, count: Int(n)) }
	public static func _read(_ d: Data) -> CGImage? { d.withUnsafeBytes { CGImage(_handle: pk_image_data($0.baseAddress, Int64($0.count))) } }
}
public final class CGDataProvider: @unchecked Sendable {
	public let data: Data?
	public init?(data: Data) { self.data = data }
	public convenience init?(url: URL) { guard let d = try? Data(contentsOf: url) else { return nil }; self.init(data: d) }
}

/// The memory behind a bitmap context. If the app gave its own, what is drawn shows up there too.
final class _Canvas {
	let handle: OpaquePointer, memory: UnsafeMutableRawPointer, own: Bool, width: Int, height: Int, row: Int, bytes: _Bytes
	init?(_ w: Int, _ h: Int, _ data: UnsafeMutableRawPointer?, _ row: Int, _ b: _Bytes) {
		guard let c = pk_canvas(Int32(clamping: w), Int32(clamping: h), 1) else { return nil }
		let step = b.grey ? 1 : 4
		self.row = max(row, w * step); handle = c; width = w; height = h; bytes = b; own = data == nil
		memory = data ?? UnsafeMutableRawPointer.allocate(byteCount: self.row * h, alignment: 16)
		if data == nil { memory.initializeMemory(as: UInt8.self, repeating: 0, count: self.row * h) } else if b.plain { pk_canvas_pixels(c, memory, Int64(self.row), b.premultiplied, true) }
	}
	deinit { out(); pk_canvas_free(handle); if own { memory.deallocate() } }
	func out() { if !own { sync() } }
	func sync() {
		if bytes.plain { pk_canvas_pixels(handle, memory, Int64(row), bytes.premultiplied, false); return }
		var all = [UInt8](repeating: 0, count: width * height * 4)
		pk_canvas_pixels(handle, &all, Int64(width * 4), bytes.premultiplied || bytes.grey, false)
		let p = memory.assumingMemoryBound(to: UInt8.self), k = bytes.order
		for y in 0..<height { for x in 0..<width {
			let i = (y * width + x) * 4
			if bytes.grey { p[y * row + x] = UInt8((Int(all[i]) * 299 + Int(all[i + 1]) * 587 + Int(all[i + 2]) * 114) / 1000); continue }
			let o = y * row + x * 4
			p[o + k.0] = all[i]; p[o + k.1] = all[i + 1]; p[o + k.2] = all[i + 2]; p[o + k.3] = all[i + 3]
		} }
	}
}
extension CGContext {
	public convenience init?(data: UnsafeMutableRawPointer?, width: Int, height: Int, bitsPerComponent: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: UInt32) {
		guard bitsPerComponent == 8 || data == nil, let c = _Canvas(width, height, data, bytesPerRow, _Bytes(bitmapInfo, components: space.numberOfComponents)) else { return nil }
		self.init(c)
		_up = true
		translateBy(x: 0, y: CGFloat(height)); scaleBy(x: 1, y: -1)
	}
	/// A bitmap of so many points, whose pixels may be finer. y grows downwards, as in windows.
	public convenience init?(_points size: CGSize, scale: CGFloat) {
		guard let c = _Canvas(Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)), nil, 0, _Bytes(1, components: 3)) else { return nil }
		self.init(c)
		scaleBy(x: scale, y: scale)
	}
	public func makeImage() -> CGImage? { _canvas.flatMap { CGImage(_handle: pk_canvas_image($0.handle)) } }
	public var width: Int { _canvas?.width ?? 0 }
	public var height: Int { _canvas?.height ?? 0 }
	public var bytesPerRow: Int { _canvas?.row ?? 0 }
	public var bitsPerComponent: Int { 8 }
	public var bitsPerPixel: Int { _canvas?.bytes.grey == true ? 8 : 32 }
	public var data: UnsafeMutableRawPointer? { _canvas.map { $0.sync(); return $0.memory } }
	public func flush() { _canvas?.out() }
	public func synchronize() { _canvas?.out() }
	public func clear(_ r: CGRect) { pk_clear_rect(_handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)) }
	public func setShouldAntialias(_ on: Bool) { pk_antialias(_handle, on) }
	public func setAllowsAntialiasing(_ on: Bool) { pk_antialias(_handle, on) }
	public func setLineDash(phase: CGFloat, lengths: [CGFloat]) { pk_line_dash(_handle, lengths.map(Double.init), Int64(lengths.count), Double(phase)) }
	public func addLines(between points: [CGPoint]) { if let f = points.first { move(to: f); for p in points.dropFirst() { addLine(to: p) } } }
	public func addRects(_ all: [CGRect]) { for r in all { addRect(r) } }
	public func fill(_ all: [CGRect]) { for r in all { fill(r) } }
	public func strokeLineSegments(between p: [CGPoint]) { for n in stride(from: 0, to: p.count - 1, by: 2) { move(to: p[n]); addLine(to: p[n + 1]) }; strokePath() }
	public func stroke(_ r: CGRect, width: CGFloat) { setLineWidth(width); stroke(r) }
	public func drawPath(using mode: CGPathDrawingMode) {
		let p = _path
		if mode != .stroke { fillPath(using: mode == .eoFill || mode == .eoFillStroke ? .evenOdd : .winding) }
		if mode != .fill, mode != .eoFill { beginPath(); addPath(p); strokePath() }
	}
	public func drawLinearGradient(_ g: CGGradient, start: CGPoint, end: CGPoint, options: CGGradientDrawingOptions) { let big = CGPath(rect: CGRect(x: -1e5, y: -1e5, width: 2e5, height: 2e5)); pk_fill_gradient(_handle, big.steps, Int64(big.steps.count / 7), 0, [Double(start.x), Double(start.y), Double(end.x), Double(end.y)], g.stops, Int64(g.stops.count / 5), false) }
	public func drawRadialGradient(_ g: CGGradient, startCenter: CGPoint, startRadius: CGFloat, endCenter: CGPoint, endRadius: CGFloat, options: CGGradientDrawingOptions) { let r = options.contains(.drawsAfterEndLocation) ? 1e5 : endRadius, big = CGPath(ellipseIn: CGRect(x: endCenter.x - r, y: endCenter.y - r, width: 2 * r, height: 2 * r)); pk_fill_gradient(_handle, big.steps, Int64(big.steps.count / 7), 1, [Double(endCenter.x), Double(endCenter.y), Double(startRadius), Double(endRadius)], g.stops, Int64(g.stops.count / 5), false) }
}
public enum CGPathDrawingMode: Int32, Sendable { case fill, eoFill, stroke, fillStroke, eoFillStroke }
public struct CGGradientDrawingOptions: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let drawsBeforeStartLocation = Self(rawValue: 1), drawsAfterEndLocation = Self(rawValue: 2) }
public final class CGGradient: @unchecked Sendable {
	let stops: [Double]
	public init?(colorsSpace: CGColorSpace?, colors: [Any], locations: UnsafePointer<CGFloat>?) {
		let all = colors.compactMap { $0 as? CGColor }
		if all.isEmpty { return nil }
		stops = all.enumerated().flatMap { n, c in [locations.map { Double($0[n]) } ?? Double(n) / Double(max(1, all.count - 1))] + c.components!.map(Double.init) }
	}
	public convenience init?(colorsSpace s: CGColorSpace?, colors: [Any], locations: [CGFloat]) { self.init(colorsSpace: s, colors: colors, locations: locations.isEmpty ? nil : locations.withUnsafeBufferPointer { $0.baseAddress }) }
}
