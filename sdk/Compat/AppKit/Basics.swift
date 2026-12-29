// Colours, fonts, pictures and the graphics context of AppKit, on PacificKit's C interface.
@_exported import Foundation
@_exported import CoreGraphics
@_exported import QuartzCore
@_exported import DeveloperToolsSupport
import CPacific

public final class NSColorSpace: @unchecked Sendable { public static let sRGB = NSColorSpace(), deviceRGB = NSColorSpace(), genericRGB = NSColorSpace() }

/// A colour. The system's own colours are looked up in PacificKit's palette each time, so they follow light and dark.
open class NSColor: NSObject, @unchecked Sendable {
	let make: () -> (CGFloat, CGFloat, CGFloat, CGFloat)
	init(_ make: @escaping () -> (CGFloat, CGFloat, CGFloat, CGFloat)) { self.make = make }
	public convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init { (r, g, b, a) } }
	public convenience init(red r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init { (r, g, b, a) } }
	public convenience init(calibratedRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init { (r, g, b, a) } }
	public convenience init(white w: CGFloat, alpha a: CGFloat) { self.init { (w, w, w, a) } }
	public convenience init(calibratedWhite w: CGFloat, alpha a: CGFloat) { self.init { (w, w, w, a) } }
	public convenience init?(cgColor: CGColor) { let c = cgColor.components!; self.init { (c[0], c[1], c[2], c[3]) } }
	public convenience init(hue h: CGFloat, saturation s: CGFloat, brightness v: CGFloat, alpha a: CGFloat) {
		func f(_ n: CGFloat) -> CGFloat { let k = (n + h * 6).truncatingRemainder(dividingBy: 6); return v - v * s * max(0, min(k, 4 - k, 1)) }
		self.init { (f(5), f(3), f(1), a) }
	}
	/// A colour set from an asset catalog needs its catalog compiled, so until then a missing one is grey.
	public convenience init(resource: ColorResource) { self.init { (0.5, 0.5, 0.5, 1) } }
	public convenience init?(named: String) { return nil }
	static func system(_ name: String, _ light: (CGFloat, CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> NSColor {
		NSColor { var c = [0.0, 0, 0, 0]; if !name.isEmpty, pk_color(name, &c) { return (c[0], c[1], c[2], c[3]) }; return pk_dark() ? dark : light }
	}
	static func pair(_ l: Int, _ d: Int) -> NSColor {
		func c(_ v: Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) { (CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1) }
		return system("", c(l), c(d))
	}
	public var redComponent: CGFloat { make().0 }
	public var greenComponent: CGFloat { make().1 }
	public var blueComponent: CGFloat { make().2 }
	public var alphaComponent: CGFloat { make().3 }
	public var cgColor: CGColor { let c = make(); return CGColor(red: c.0, green: c.1, blue: c.2, alpha: c.3) }
	public func usingColorSpace(_ s: NSColorSpace) -> NSColor? { let c = make(); return NSColor { c } }
	public func withAlphaComponent(_ a: CGFloat) -> NSColor { let m = make; return NSColor { let c = m(); return (c.0, c.1, c.2, a) } }
	public func getRed(_ r: UnsafeMutablePointer<CGFloat>?, green g: UnsafeMutablePointer<CGFloat>?, blue b: UnsafeMutablePointer<CGFloat>?, alpha a: UnsafeMutablePointer<CGFloat>?) {
		let c = make(); r?.pointee = c.0; g?.pointee = c.1; b?.pointee = c.2; a?.pointee = c.3
	}
	public func blended(withFraction f: CGFloat, of o: NSColor) -> NSColor? { let a = make(), b = o.make(); return NSColor { (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f, a.3 + (b.3 - a.3) * f) } }
	public func setFill() { NSGraphicsContext.current?.cgContext.setFillColor(cgColor) }
	public func setStroke() { NSGraphicsContext.current?.cgContext.setStrokeColor(cgColor) }
	public func set() { setFill(); setStroke() }

	public static let black = NSColor(white: 0, alpha: 1), white = NSColor(white: 1, alpha: 1), clear = NSColor(white: 0, alpha: 0), gray = NSColor(white: 0.5, alpha: 1), darkGray = NSColor(white: 0.333, alpha: 1), lightGray = NSColor(white: 0.667, alpha: 1)
	public static let red = NSColor(red: 1, green: 0, blue: 0, alpha: 1), green = NSColor(red: 0, green: 1, blue: 0, alpha: 1), blue = NSColor(red: 0, green: 0, blue: 1, alpha: 1), yellow = NSColor(red: 1, green: 1, blue: 0, alpha: 1), orange = NSColor(red: 1, green: 0.5, blue: 0, alpha: 1), purple = NSColor(red: 0.5, green: 0, blue: 0.5, alpha: 1)
	public static let systemRed = pair(0xff3b30, 0xff453a), systemOrange = pair(0xff9500, 0xff9f0a), systemYellow = pair(0xffcc00, 0xffd60a), systemGreen = pair(0x28cd41, 0x32d74b), systemMint = pair(0x00c7be, 0x66d4cf), systemTeal = pair(0x59adc4, 0x6ac4dc), systemCyan = pair(0x55bef0, 0x5ac8f5)
	public static let systemBlue = pair(0x007aff, 0x0a84ff), systemIndigo = pair(0x5856d6, 0x5e5ce6), systemPurple = pair(0xaf52de, 0xbf5af2), systemPink = pair(0xff2d55, 0xff375f), systemBrown = pair(0xa2845e, 0xac8e68), systemGray = pair(0x8e8e93, 0x98989d)
	public static let labelColor = system("text", (0, 0, 0, 0.85), (1, 1, 1, 0.85)), secondaryLabelColor = system("dim", (0, 0, 0, 0.5), (1, 1, 1, 0.55)), tertiaryLabelColor = system("", (0, 0, 0, 0.26), (1, 1, 1, 0.25)), quaternaryLabelColor = system("", (0, 0, 0, 0.1), (1, 1, 1, 0.1))
	public static let textColor = labelColor, windowBackgroundColor = system("window", (0.93, 0.93, 0.93, 1), (0.12, 0.12, 0.12, 1)), controlBackgroundColor = system("pane", (1, 1, 1, 1), (0.12, 0.12, 0.12, 1)), textBackgroundColor = controlBackgroundColor, controlColor = system("key", (1, 1, 1, 1), (1, 1, 1, 0.25))
	public static let controlAccentColor = system("accent", (0.04, 0.48, 1, 1), (0.04, 0.48, 1, 1)), selectedContentBackgroundColor = controlAccentColor, linkColor = controlAccentColor, separatorColor = system("line", (0, 0, 0, 0.1), (1, 1, 1, 0.1)), gridColor = separatorColor, controlTextColor = labelColor, placeholderTextColor = tertiaryLabelColor, underPageBackgroundColor = windowBackgroundColor, shadowColor = black
}

open class NSFont: NSObject, @unchecked Sendable {
	public struct Weight: Hashable, RawRepresentable, Sendable {
		public var rawValue: CGFloat
		public init(rawValue: CGFloat) { self.rawValue = rawValue }
		public static let ultraLight = Weight(rawValue: -0.8), thin = Weight(rawValue: -0.6), light = Weight(rawValue: -0.4), regular = Weight(rawValue: 0), medium = Weight(rawValue: 0.23), semibold = Weight(rawValue: 0.3), bold = Weight(rawValue: 0.4), heavy = Weight(rawValue: 0.56), black = Weight(rawValue: 0.62)
		var number: Int32 { [(-0.7, 100), (-0.5, 200), (-0.2, 300), (0.1, 400), (0.26, 500), (0.35, 600), (0.48, 700), (0.59, 800)].first { rawValue < $0.0 }?.1 ?? 900 }
	}
	public let pointSize: CGFloat, fontName: String
	let weight: Int32, design: Int32, slanted: Bool
	init(_ name: String, _ size: CGFloat, _ weight: Int32 = 400, _ design: Int32 = 0, slanted: Bool = false) { fontName = name; pointSize = size; self.weight = weight; self.design = design; self.slanted = slanted }
	public convenience init?(name: String, size: CGFloat) { self.init(name, size) }
	public static func systemFont(ofSize s: CGFloat, weight: Weight = .regular) -> NSFont { NSFont("", s, weight.number) }
	public static func boldSystemFont(ofSize s: CGFloat) -> NSFont { NSFont("", s, 700) }
	public static func monospacedSystemFont(ofSize s: CGFloat, weight: Weight = .regular) -> NSFont { NSFont("", s, weight.number, 3) }
	public static func monospacedDigitSystemFont(ofSize s: CGFloat, weight: Weight = .regular) -> NSFont { NSFont("", s, weight.number, 4) }
	public static let systemFontSize: CGFloat = 13, smallSystemFontSize: CGFloat = 11, labelFontSize: CGFloat = 10
	public var familyName: String? { fontName.isEmpty ? "Inter" : fontName }
}

public enum NSTextAlignment: Int, Sendable { case left, center, right, justified, natural }

/// One style of text, measured and drawn. AppKit's labels and String drawing use it.
final class TextPiece {
	let handle: OpaquePointer
	var layout = pk_text_layout(width: -1, lines: 0, truncation: 0, line_spacing: 0, smallest: 1, alignment: 0)
	init(_ s: String, _ font: NSFont, _ color: NSColor) {
		NSApplication.shared._start() // fonts belong to a screen, and text may be measured before the app runs
		let c = color.make()
		handle = s.withCString { text in font.fontName.withCString { name in
			var run = pk_run_of_text(text: text, family: font.fontName.isEmpty ? nil : name, size: Double(font.pointSize), weight: font.weight, design: font.design, italic: font.slanted, underline: false, strike: false, spacing: 0, rgba: (Double(c.0), Double(c.1), Double(c.2), Double(c.3)), rise: 0, back: (0, 0, 0, 0), digits: false)
			return pk_text_new(&run, 1)
		} }
	}
	init(handle h: OpaquePointer) { handle = h }
	deinit { pk_text_free(handle) }
	var size: CGSize { let s = pk_text_measure(handle, &layout); return CGSize(width: s.width.rounded(.up), height: s.height.rounded(.up)) }
	func draw(_ c: CGContext, _ r: CGRect) { c._upright(r) { pk_text_draw(handle, c._handle, Double(r.minX), Double(r.minY), Double(r.width), &layout) } }
}

public struct NSCompositingOperation: RawRepresentable, Sendable {
	public var rawValue: UInt
	public init(rawValue: UInt) { self.rawValue = rawValue }
	public static let copy = NSCompositingOperation(rawValue: 1), sourceOver = NSCompositingOperation(rawValue: 2)
}

open class NSGraphicsContext: NSObject {
	nonisolated(unsafe) public static var current: NSGraphicsContext?
	nonisolated(unsafe) private static var kept: [NSGraphicsContext?] = []
	public let cgContext: CGContext
	public var graphicsPort: CGContext { cgContext }
	public let isFlipped: Bool
	public init(cgContext: CGContext, flipped: Bool) { self.cgContext = cgContext; isFlipped = flipped }
	public func saveGraphicsState() { cgContext.saveGState() }
	public func restoreGraphicsState() { cgContext.restoreGState() }
	public static func saveGraphicsState() { kept.append(current); current?.saveGraphicsState() }
	public static func restoreGraphicsState() { if let last = kept.popLast() { last?.restoreGraphicsState(); current = last } }
	public convenience init?(bitmapImageRep rep: NSBitmapImageRep) { guard let c = rep._context() else { return nil }; self.init(cgContext: c, flipped: false) }
	public enum ImageInterpolation: Sendable { case `default`, none, low, medium, high }
	public var imageInterpolation = ImageInterpolation.default, shouldAntialias = true
	public static var currentContextDrawingToScreen: Bool { true }
	public func flushGraphics() {}
}
extension NSRect { public func fill() { NSGraphicsContext.current?.cgContext.fill(self) } }

open class NSBezierPath: NSObject {
	public let cgPath = CGMutablePath()
	public var lineWidth: CGFloat = 1
	public override init() {}
	public convenience init(rect: NSRect) { self.init(); cgPath.addRect(rect) }
	public convenience init(ovalIn r: NSRect) { self.init(); cgPath.addEllipse(in: r) }
	public convenience init(roundedRect r: NSRect, xRadius: CGFloat, yRadius: CGFloat) { self.init(); cgPath.addRoundedRect(in: r, cornerWidth: xRadius, cornerHeight: yRadius) }
	public func move(to p: NSPoint) { cgPath.move(to: p) }
	public func line(to p: NSPoint) { cgPath.addLine(to: p) }
	public func curve(to p: NSPoint, controlPoint1 a: NSPoint, controlPoint2 b: NSPoint) { cgPath.addCurve(to: p, control1: a, control2: b) }
	public func appendArc(withCenter c: NSPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool = false) { cgPath.addArc(center: c, radius: radius, startAngle: startAngle * .pi / 180, endAngle: endAngle * .pi / 180, clockwise: clockwise) }
	public func close() { cgPath.closeSubpath() }
	public func fill() { if let c = NSGraphicsContext.current?.cgContext { c.addPath(cgPath); c.fillPath() } }
	public func stroke() { if let c = NSGraphicsContext.current?.cgContext { c.setLineWidth(lineWidth); c.addPath(cgPath); c.strokePath() } }
	public func addClip() { if let c = NSGraphicsContext.current?.cgContext { c.addPath(cgPath); c.clip() } }
}
