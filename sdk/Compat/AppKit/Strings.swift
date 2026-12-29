// Words with a look of their own: attributed strings, and drawing and measuring them in a view or a picture.
import CoreGraphics
import CPacific
import Foundation

extension NSAttributedString.Key {
	public static let font = NSAttributedString.Key("NSFont"), foregroundColor = NSAttributedString.Key("NSColor"), backgroundColor = NSAttributedString.Key("NSBackgroundColor"), paragraphStyle = NSAttributedString.Key("NSParagraphStyle"), underlineStyle = NSAttributedString.Key("NSUnderline"), underlineColor = NSAttributedString.Key("NSUnderlineColor"), strikethroughStyle = NSAttributedString.Key("NSStrikethrough"), strikethroughColor = NSAttributedString.Key("NSStrikethroughColor"), kern = NSAttributedString.Key("NSKern"), tracking = NSAttributedString.Key("CTTracking"), baselineOffset = NSAttributedString.Key("NSBaselineOffset"), shadow = NSAttributedString.Key("NSShadow"), strokeWidth = NSAttributedString.Key("NSStrokeWidth"), strokeColor = NSAttributedString.Key("NSStrokeColor"), link = NSAttributedString.Key("NSLink"), attachment = NSAttributedString.Key("NSAttachment"), ligature = NSAttributedString.Key("NSLigature"), toolTip = NSAttributedString.Key("NSToolTip"), cursor = NSAttributedString.Key("NSCursor"), obliqueness = NSAttributedString.Key("NSObliqueness")
}
public struct NSUnderlineStyle: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let single = Self(rawValue: 1), thick = Self(rawValue: 2), double = Self(rawValue: 9), patternDot = Self(rawValue: 0x100), patternDash = Self(rawValue: 0x200), byWord = Self(rawValue: 0x8000) }
public enum NSLineBreakMode: UInt, Sendable { case byWordWrapping, byCharWrapping, byClipping, byTruncatingHead, byTruncatingTail, byTruncatingMiddle }
open class NSParagraphStyle: NSObject, @unchecked Sendable {
	public static let `default` = NSParagraphStyle()
	public static func defaultParagraphStyle() -> NSParagraphStyle { .default }
	open internal(set) var _a = NSTextAlignment.natural, _b = NSLineBreakMode.byWordWrapping, _s: CGFloat = 0, _p: CGFloat = 0, _h: CGFloat = 0, _f: CGFloat = 0, _m: CGFloat = 0, _x: CGFloat = 0, _t: CGFloat = 0
	open var alignment: NSTextAlignment { _a }
	open var lineBreakMode: NSLineBreakMode { _b }
	open var lineSpacing: CGFloat { _s }
	open var paragraphSpacing: CGFloat { _p }
	open override func mutableCopy() -> Any { let m = NSMutableParagraphStyle(); m._a = _a; m._b = _b; m._s = _s; m._p = _p; m._h = _h; m._f = _f; m._m = _m; m._x = _x; m._t = _t; return m }
}
open class NSMutableParagraphStyle: NSParagraphStyle, @unchecked Sendable {
	open override var alignment: NSTextAlignment { get { _a } set { _a = newValue } }
	open override var lineBreakMode: NSLineBreakMode { get { _b } set { _b = newValue } }
	open override var lineSpacing: CGFloat { get { _s } set { _s = newValue } }
	open override var paragraphSpacing: CGFloat { get { _p } set { _p = newValue } }
	open var headIndent: CGFloat { get { _h } set { _h = newValue } }
	open var firstLineHeadIndent: CGFloat { get { _f } set { _f = newValue } }
	open var minimumLineHeight: CGFloat { get { _m } set { _m = newValue } }
	open var maximumLineHeight: CGFloat { get { _x } set { _x = newValue } }
	open var tailIndent: CGFloat { get { _t } set { _t = newValue } }
	open var lineHeightMultiple: CGFloat { get { 0 } set {} }
}
open class NSShadow: NSObject, @unchecked Sendable { open var shadowOffset = NSSize.zero, shadowBlurRadius: CGFloat = 0, shadowColor: NSColor? = NSColor.black.withAlphaComponent(0.33); open func set() {} }

public struct NSStringDrawingOptions: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let usesLineFragmentOrigin = Self(rawValue: 1), usesFontLeading = Self(rawValue: 2), truncatesLastVisibleLine = Self(rawValue: 32) }
extension NSAttributedString {
	private func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? Int).map(Double.init) ?? (v as? Double) ?? (v as? CGFloat).map(Double.init) }
	func _piece(_ width: CGFloat?) -> TextPiece {
		NSApplication.shared._start()
		var kept: [UnsafeMutablePointer<CChar>] = [], runs: [pk_run_of_text] = [], style: NSParagraphStyle?, shade: NSShadow?
		defer { for k in kept { free(k) } }
		func text(_ s: String) -> UnsafePointer<CChar> { let p = strdup(s)!; kept.append(p); return UnsafePointer(p) }
		let whole = string as NSString
		enumerateAttributes(in: NSRange(location: 0, length: length)) { a, r, _ in
			let f = a[.font] as? NSFont ?? NSFont("Helvetica", 12), c = (a[.foregroundColor] as? NSColor ?? .black).make()
			style = style ?? a[.paragraphStyle] as? NSParagraphStyle; shade = shade ?? a[.shadow] as? NSShadow
			let b = (a[.backgroundColor] as? NSColor)?.make() ?? (0, 0, 0, 0)
			runs.append(pk_run_of_text(text: text(whole.substring(with: r)), family: f.fontName.isEmpty ? nil : text(f.fontName), size: Double(f.pointSize), weight: f.weight, design: f.design, italic: f.slanted || number(a[.obliqueness]) ?? 0 != 0, underline: number(a[.underlineStyle]) ?? 0 != 0 || a[.link] != nil, strike: number(a[.strikethroughStyle]) ?? 0 != 0, spacing: number(a[.kern]) ?? number(a[.tracking]) ?? 0, rgba: (Double(c.0), Double(c.1), Double(c.2), Double(c.3)), rise: number(a[.baselineOffset]) ?? 0, back: (Double(b.0), Double(b.1), Double(b.2), Double(b.3)), digits: f.design == 4))
		}
		if runs.isEmpty { runs.append(pk_run_of_text(text: text(""), family: nil, size: 12, weight: 400, design: 0, italic: false, underline: false, strike: false, spacing: 0, rgba: (0, 0, 0, 1), rise: 0, back: (0, 0, 0, 0), digits: false)) }
		let p = TextPiece(handle: pk_text_new(&runs, Int64(runs.count))!)
		if let s = shade { let c = (s.shadowColor ?? .black).make(); pk_text_shadow(p.handle, Double(s.shadowBlurRadius), Double(-s.shadowOffset.height), Double(c.3)) }
		if let width, width < 1e6 { p.layout.width = Double(width) }
		if let s = style {
			p.layout.alignment = s.alignment == .center ? 1 : s.alignment == .right ? 2 : 0; p.layout.line_spacing = Double(s.lineSpacing)
			if s.lineBreakMode.rawValue >= 2 { p.layout.lines = 1; p.layout.truncation = s.lineBreakMode == .byTruncatingHead ? 1 : s.lineBreakMode == .byTruncatingMiddle ? 2 : 0 }
		}
		return p
	}
	public func size() -> NSSize { length == 0 ? .zero : _piece(nil).size }
	public func boundingRect(with s: NSSize, options: NSStringDrawingOptions = [], context: Any? = nil) -> NSRect { length == 0 ? .zero : NSRect(origin: .zero, size: _piece(options.contains(.usesLineFragmentOrigin) && s.width > 0 ? s.width : nil).size) }
	public func draw(at p: NSPoint) { guard length > 0, let c = NSGraphicsContext.current?.cgContext else { return }; let t = _piece(nil); t.draw(c, NSRect(origin: p, size: t.size)) }
	public func draw(in r: NSRect) { draw(with: r, options: .usesLineFragmentOrigin) }
	public func draw(with r: NSRect, options: NSStringDrawingOptions = [], context: Any? = nil) {
		guard length > 0, let c = NSGraphicsContext.current?.cgContext else { return }
		c.saveGState(); if options.contains(.usesLineFragmentOrigin) { c.clip(to: r.insetBy(dx: -2, dy: -2)) }
		_piece(r.width).draw(c, r)
		c.restoreGState()
	}
}
extension String {
	public func size(withAttributes a: [NSAttributedString.Key: Any]? = nil) -> NSSize { NSAttributedString(string: self, attributes: a).size() }
	public func draw(at p: NSPoint, withAttributes a: [NSAttributedString.Key: Any]? = nil) { NSAttributedString(string: self, attributes: a).draw(at: p) }
	public func draw(in r: NSRect, withAttributes a: [NSAttributedString.Key: Any]? = nil) { NSAttributedString(string: self, attributes: a).draw(in: r) }
	public func boundingRect(with s: NSSize, options: NSStringDrawingOptions = [], attributes a: [NSAttributedString.Key: Any]? = nil, context: Any? = nil) -> NSRect { NSAttributedString(string: self, attributes: a).boundingRect(with: s, options: options) }
}
extension NSString {
	private var plain: String { substring(from: 0) }
	public func size(withAttributes a: [NSAttributedString.Key: Any]? = nil) -> NSSize { plain.size(withAttributes: a) }
	public func draw(at p: NSPoint, withAttributes a: [NSAttributedString.Key: Any]? = nil) { plain.draw(at: p, withAttributes: a) }
	public func draw(in r: NSRect, withAttributes a: [NSAttributedString.Key: Any]? = nil) { plain.draw(in: r, withAttributes: a) }
	public func boundingRect(with s: NSSize, options: NSStringDrawingOptions = [], attributes a: [NSAttributedString.Key: Any]? = nil, context: Any? = nil) -> NSRect { plain.boundingRect(with: s, options: options, attributes: a) }
}

// ---- fonts
public struct NSFontTraitMask: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let italicFontMask = Self(rawValue: 1), boldFontMask = Self(rawValue: 2), unboldFontMask = Self(rawValue: 4), unitalicFontMask = Self(rawValue: 0x1000000), fixedPitchFontMask = Self(rawValue: 0x400) }
open class NSFontDescriptor: NSObject, @unchecked Sendable {
	public struct SymbolicTraits: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let italic = Self(rawValue: 1), bold = Self(rawValue: 2), monoSpace = Self(rawValue: 1024), expanded = Self(rawValue: 32), condensed = Self(rawValue: 64) }
	public enum SystemDesign: Sendable { case `default`, serif, rounded, monospaced }
	let font: NSFont
	init(_ f: NSFont) { font = f }
	public var pointSize: CGFloat { font.pointSize }
	public var symbolicTraits: SymbolicTraits { var t: SymbolicTraits = []; if font.weight >= 600 { t.insert(.bold) }; if font.slanted { t.insert(.italic) }; if font.design == 3 { t.insert(.monoSpace) }; return t }
	public func withSymbolicTraits(_ t: SymbolicTraits) -> NSFontDescriptor { NSFontDescriptor(NSFont(font.fontName, font.pointSize, t.contains(.bold) ? max(700, font.weight) : min(font.weight, 500), t.contains(.monoSpace) ? 3 : font.design, slanted: t.contains(.italic))) }
	public func withDesign(_ d: SystemDesign) -> NSFontDescriptor? { NSFontDescriptor(NSFont(font.fontName, font.pointSize, font.weight, d == .serif ? 1 : d == .rounded ? 2 : d == .monospaced ? 3 : 0, slanted: font.slanted)) }
}
extension NSFont {
	public enum TextStyle: Sendable { case largeTitle, title1, title2, title3, headline, subheadline, body, callout, footnote, caption1, caption2 }
	public convenience init?(descriptor d: NSFontDescriptor, size: CGFloat) { self.init(d.font.fontName, size > 0 ? size : d.font.pointSize, d.font.weight, d.font.design, slanted: d.font.slanted) }
	public static func preferredFont(forTextStyle s: TextStyle, options: [String: Any] = [:]) -> NSFont {
		let k: (CGFloat, Int32) = switch s { case .largeTitle: (26, 400); case .title1: (22, 400); case .title2: (17, 400); case .title3: (15, 400); case .headline: (13, 700); case .subheadline: (11, 400); case .body: (13, 400); case .callout: (12, 400); case .footnote: (10, 400); case .caption1: (10, 400); case .caption2: (10, 500) }
		return NSFont("", k.0, k.1)
	}
	public static func menuFont(ofSize s: CGFloat) -> NSFont { systemFont(ofSize: s > 0 ? s : 13) }
	public static func titleBarFont(ofSize s: CGFloat) -> NSFont { NSFont("", s > 0 ? s : 13, 700) }
	public static func messageFont(ofSize s: CGFloat) -> NSFont { systemFont(ofSize: s > 0 ? s : 13) }
	public static func labelFont(ofSize s: CGFloat) -> NSFont { systemFont(ofSize: s > 0 ? s : 10) }
	public static func toolTipsFont(ofSize s: CGFloat) -> NSFont { systemFont(ofSize: s > 0 ? s : 11) }
	public static func controlContentFont(ofSize s: CGFloat) -> NSFont { systemFont(ofSize: s > 0 ? s : 12) }
	public static func userFixedPitchFont(ofSize s: CGFloat) -> NSFont? { NSFont("", s > 0 ? s : 11, 400, 3) }
	public static func systemFontSize(for c: NSControl.ControlSize) -> CGFloat { c == .mini ? 9 : c == .small ? 11 : 13 }
	public var fontDescriptor: NSFontDescriptor { NSFontDescriptor(self) }
	public var displayName: String? { familyName }
	public func withSize(_ s: CGFloat) -> NSFont { NSFont(fontName, s, weight, design, slanted: slanted) }
	private var sample: pk_text_size { let p = TextPiece("Hg", self, .black); return pk_text_measure(p.handle, &p.layout) }
	public var ascender: CGFloat { CGFloat(sample.first_baseline) }
	public var descender: CGFloat { let s = sample; return -CGFloat(s.height - s.first_baseline) }
	public var capHeight: CGFloat { pointSize * 0.727 }
	public var xHeight: CGFloat { pointSize * 0.546 }
	public var leading: CGFloat { 0 }
	public var isFixedPitch: Bool { design == 3 }
}
open class NSFontManager: NSObject, @unchecked Sendable {
	public static let shared = NSFontManager()
	open func convert(_ f: NSFont, toHaveTrait t: NSFontTraitMask) -> NSFont { NSFont(f.fontName, f.pointSize, t.contains(.boldFontMask) ? 700 : t.contains(.unboldFontMask) ? 400 : f.weight, t.contains(.fixedPitchFontMask) ? 3 : f.design, slanted: t.contains(.italicFontMask) || f.slanted && !t.contains(.unitalicFontMask)) }
	open func convert(_ f: NSFont, toSize s: CGFloat) -> NSFont { f.withSize(s) }
	open func traits(of f: NSFont) -> NSFontTraitMask { var t: NSFontTraitMask = []; if f.weight >= 600 { t.insert(.boldFontMask) }; if f.slanted { t.insert(.italicFontMask) }; return t }
	open var availableFontFamilies: [String] {
		NSApplication.shared._start()
		var n: Int64 = 0
		guard let p = pk_fonts(&n) else { return [] }
		defer { pk_free(p) }
		return String(decoding: UnsafeRawBufferPointer(start: p, count: Int(n)), as: UTF8.self).split(separator: "\n").map(String.init)
	}
	open var availableFonts: [String] { availableFontFamilies }
}
extension NSControl { public enum ControlSize: UInt, Sendable { case regular, small, mini, large } }
