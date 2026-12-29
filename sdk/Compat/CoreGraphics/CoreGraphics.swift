// CoreGraphics' value types, paths and drawing, on PacificKit's C interface.
@_exported import Foundation
import CPacific

public typealias CGFloatPair = (CGFloat, CGFloat)

public struct CGVector: Equatable, Sendable {
	public var dx, dy: CGFloat
	public static let zero = CGVector(dx: 0, dy: 0)
	public init() { dx = 0; dy = 0 }
	public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
}

public struct CGAffineTransform: Equatable, Hashable, Codable, Sendable {
	public var a, b, c, d, tx, ty: CGFloat
	public static let identity = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
	public init() { a = 0; b = 0; c = 0; d = 0; tx = 0; ty = 0 }
	public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) { self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty }
	public init(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ tx: CGFloat, _ ty: CGFloat) { self.init(a: a, b: b, c: c, d: d, tx: tx, ty: ty) }
	public init(translationX x: CGFloat, y: CGFloat) { self.init(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y) }
	public init(scaleX x: CGFloat, y: CGFloat) { self.init(a: x, b: 0, c: 0, d: y, tx: 0, ty: 0) }
	public init(rotationAngle r: CGFloat) { self.init(a: cos(r), b: sin(r), c: -sin(r), d: cos(r), tx: 0, ty: 0) }
	public var isIdentity: Bool { self == .identity }
	public func concatenating(_ t: CGAffineTransform) -> CGAffineTransform {
		CGAffineTransform(a: a * t.a + b * t.c, b: a * t.b + b * t.d, c: c * t.a + d * t.c, d: c * t.b + d * t.d, tx: tx * t.a + ty * t.c + t.tx, ty: tx * t.b + ty * t.d + t.ty)
	}
	public func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { CGAffineTransform(translationX: x, y: y).concatenating(self) }
	public func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { CGAffineTransform(scaleX: x, y: y).concatenating(self) }
	public func rotated(by r: CGFloat) -> CGAffineTransform { CGAffineTransform(rotationAngle: r).concatenating(self) }
	public func inverted() -> CGAffineTransform {
		let det = a * d - b * c
		if det == 0 { return self }
		return CGAffineTransform(a: d / det, b: -b / det, c: -c / det, d: a / det, tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
	}
}
extension CGPoint { public func applying(_ t: CGAffineTransform) -> CGPoint { CGPoint(x: t.a * x + t.c * y + t.tx, y: t.b * x + t.d * y + t.ty) } }
extension CGSize { public func applying(_ t: CGAffineTransform) -> CGSize { CGSize(width: t.a * width + t.c * height, height: t.b * width + t.d * height) } }
extension CGRect {
	/// The smallest upright box around where its corners go.
	public func applying(_ t: CGAffineTransform) -> CGRect {
		if isNull || isInfinite { return self }
		let all = [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: minX, y: maxY), CGPoint(x: maxX, y: maxY)].map { $0.applying(t) }, xs = all.map(\.x), ys = all.map(\.y)
		return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
	}
}
public func CGAffineTransformConcat(_ a: CGAffineTransform, _ b: CGAffineTransform) -> CGAffineTransform { a.concatenating(b) }
public func CGAffineTransformMakeScale(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform { CGAffineTransform(scaleX: x, y: y) }
public func CGAffineTransformMakeTranslation(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform { CGAffineTransform(translationX: x, y: y) }
public func CGRectInset(_ r: CGRect, _ dx: CGFloat, _ dy: CGFloat) -> CGRect { r.insetBy(dx: dx, dy: dy) }

public enum CGLineCap: Int32, Sendable { case butt, round, square }
public enum CGLineJoin: Int32, Sendable { case miter, round, bevel }
public enum CGBlendMode: Int32, Sendable { case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference, exclusion, hue, saturation, color, luminosity }
public enum CGPathFillRule: Int, Sendable { case winding, evenOdd }

public final class CGColor: Hashable, @unchecked Sendable {
	public let components: [CGFloat]?
	public var alpha: CGFloat { components![3] }
	public var numberOfComponents: Int { 4 }
	public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { components = [red, green, blue, alpha] }
	public convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init(red: r, green: g, blue: b, alpha: a) }
	public convenience init(gray: CGFloat, alpha: CGFloat) { self.init(red: gray, green: gray, blue: gray, alpha: alpha) }
	public static let black = CGColor(gray: 0, alpha: 1), white = CGColor(gray: 1, alpha: 1), clear = CGColor(gray: 0, alpha: 0)
	public func copy(alpha: CGFloat) -> CGColor? { CGColor(red: components![0], green: components![1], blue: components![2], alpha: alpha) }
	public static func == (a: CGColor, b: CGColor) -> Bool { a.components == b.components }
	public func hash(into h: inout Hasher) { h.combine(components) }
}

public enum CGPathElementType: Int32, Sendable { case moveToPoint, addLineToPoint, addQuadCurveToPoint, addCurveToPoint, closeSubpath }
public struct CGPathElement { public var type: CGPathElementType; public var points: UnsafeMutablePointer<CGPoint> }

/// steps holds seven numbers for each element, which is how PacificKit draws paths.
public class CGPath: @unchecked Sendable {
	public fileprivate(set) var steps: [Double] = []
	public fileprivate(set) var currentPoint = CGPoint.zero
	fileprivate var first = CGPoint.zero
	init() {}
	public init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>? = nil) { _rect(rect, transform?.pointee) }
	public init(ellipseIn rect: CGRect, transform: UnsafePointer<CGAffineTransform>? = nil) { _ellipse(rect, transform?.pointee) }
	public init(roundedRect rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>? = nil) { _rounded(rect, cornerWidth, cornerHeight, transform?.pointee) }
	public var isEmpty: Bool { steps.isEmpty }

	func _step(_ kind: Double, _ p: [CGPoint], _ t: CGAffineTransform?) {
		steps.append(kind)
		for n in 0..<3 {
			let q = n < p.count ? (t.map { p[n].applying($0) } ?? p[n]) : .zero
			steps.append(Double(q.x)); steps.append(Double(q.y))
		}
		if let last = p.last { currentPoint = last }
		if kind == 0 { first = p[0] }
		if kind == 4 { currentPoint = first }
	}
	func _rect(_ r: CGRect, _ t: CGAffineTransform?) {
		_step(0, [CGPoint(x: r.minX, y: r.minY)], t); _step(1, [CGPoint(x: r.maxX, y: r.minY)], t)
		_step(1, [CGPoint(x: r.maxX, y: r.maxY)], t); _step(1, [CGPoint(x: r.minX, y: r.maxY)], t); _step(4, [], t)
	}
	func _rounded(_ r: CGRect, _ rx: CGFloat, _ ry: CGFloat, _ t: CGAffineTransform?) {
		let x = min(rx, r.width / 2), y = min(ry, r.height / 2), k: CGFloat = 0.5522847498
		func P(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: a, y: b) }
		_step(0, [P(r.minX + x, r.minY)], t)
		_step(1, [P(r.maxX - x, r.minY)], t); _step(3, [P(r.maxX - x + x * k, r.minY), P(r.maxX, r.minY + y - y * k), P(r.maxX, r.minY + y)], t)
		_step(1, [P(r.maxX, r.maxY - y)], t); _step(3, [P(r.maxX, r.maxY - y + y * k), P(r.maxX - x + x * k, r.maxY), P(r.maxX - x, r.maxY)], t)
		_step(1, [P(r.minX + x, r.maxY)], t); _step(3, [P(r.minX + x - x * k, r.maxY), P(r.minX, r.maxY - y + y * k), P(r.minX, r.maxY - y)], t)
		_step(1, [P(r.minX, r.minY + y)], t); _step(3, [P(r.minX, r.minY + y - y * k), P(r.minX + x - x * k, r.minY), P(r.minX + x, r.minY)], t)
		_step(4, [], t)
	}
	func _ellipse(_ r: CGRect, _ t: CGAffineTransform?) { _rounded(r, r.width / 2, r.height / 2, t) }
	public var boundingBox: CGRect {
		var r = CGRect.null
		for s in stride(from: 0, to: steps.count, by: 7) {
			for p in 0..<[1, 1, 2, 3, 0][Int(steps[s])] { r = r.union(CGRect(x: steps[s + 1 + 2 * p], y: steps[s + 2 + 2 * p], width: 0, height: 0)) }
		}
		return r
	}
	public func applyWithBlock(_ block: (UnsafePointer<CGPathElement>) -> Void) {
		for s in stride(from: 0, to: steps.count, by: 7) {
			var points = (0..<3).map { CGPoint(x: steps[s + 1 + 2 * $0], y: steps[s + 2 + 2 * $0]) }
			points.withUnsafeMutableBufferPointer { b in
				var e = CGPathElement(type: CGPathElementType(rawValue: Int32(steps[s]))!, points: b.baseAddress!)
				withUnsafePointer(to: &e, block)
			}
		}
	}
}
public func CGPathApply(_ path: CGPath, _ info: UnsafeMutableRawPointer?, _ function: (UnsafeMutableRawPointer?, UnsafePointer<CGPathElement>) -> Void) { path.applyWithBlock { function(info, $0) } }

public final class CGMutablePath: CGPath, @unchecked Sendable {
	public override init() { super.init() }
	public func move(to p: CGPoint, transform t: CGAffineTransform = .identity) { _step(0, [p], t) }
	public func addLine(to p: CGPoint, transform t: CGAffineTransform = .identity) { _step(1, [p], t) }
	public func addLines(between points: [CGPoint], transform t: CGAffineTransform = .identity) { for (n, p) in points.enumerated() { _step(n == 0 ? 0 : 1, [p], t) } }
	public func addQuadCurve(to p: CGPoint, control: CGPoint, transform t: CGAffineTransform = .identity) { _step(2, [control, p], t) }
	public func addCurve(to p: CGPoint, control1: CGPoint, control2: CGPoint, transform t: CGAffineTransform = .identity) { _step(3, [control1, control2, p], t) }
	public func addRect(_ r: CGRect, transform t: CGAffineTransform = .identity) { _rect(r, t) }
	public func addEllipse(in r: CGRect, transform t: CGAffineTransform = .identity) { _ellipse(r, t) }
	public func addRoundedRect(in r: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform t: CGAffineTransform = .identity) { _rounded(r, cornerWidth, cornerHeight, t) }
	public func addPath(_ p: CGPath, transform t: CGAffineTransform = .identity) { p.applyWithBlock { e in _step(Double(e.pointee.type.rawValue), (0..<[1, 1, 2, 3, 0][Int(e.pointee.type.rawValue)]).map { e.pointee.points[$0] }, t) } }
	public func addArc(center c: CGPoint, radius r: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool, transform t: CGAffineTransform = .identity) {
		var sweep = endAngle - startAngle
		if clockwise { while sweep > 0 { sweep -= 2 * .pi } } else { while sweep < 0 { sweep += 2 * .pi } }
		let parts = max(1, Int((abs(sweep) / (.pi / 2)).rounded(.up))), d = sweep / CGFloat(parts), k = 4 / 3 * tan(d / 4)
		func at(_ a: CGFloat) -> CGPoint { CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }
		_step(steps.isEmpty ? 0 : 1, [at(startAngle)], t)
		for n in 0..<parts {
			let a = startAngle + CGFloat(n) * d, b = a + d, p = at(a), q = at(b)
			_step(3, [CGPoint(x: p.x - k * r * sin(a), y: p.y + k * r * cos(a)), CGPoint(x: q.x + k * r * sin(b), y: q.y - k * r * cos(b)), q], t)
		}
	}
	public func closeSubpath() { _step(4, [], nil) }
}

public func CGImageGetWidth(_ i: CGImage) -> Int { i.width }
public func CGImageGetHeight(_ i: CGImage) -> Int { i.height }

/// Draws into a window during a draw call. Origins are at the top left unless the view is not flipped.
public final class CGContext {
	public let _handle: OpaquePointer
	let _canvas: _Canvas?
	/// Whether y grows upwards here, as in a bitmap. Pictures and words still stand upright.
	public var _up = false
	private struct State { var fill = [0.0, 0, 0, 1], stroke = [0.0, 0, 0, 1], width = 1.0, cap = CGLineCap.butt, join = CGLineJoin.miter, quality = CGInterpolationQuality.default }
	private var state = State(), saved: [State] = [], path = CGMutablePath()
	public init(_handle: OpaquePointer) { self._handle = _handle; _canvas = nil }
	init(_ c: _Canvas) { _handle = c.handle; _canvas = c }
	public func saveGState() { pk_save(_handle); saved.append(state) }
	public func restoreGState() { pk_restore(_handle); if let s = saved.popLast() { state = s } }
	public func setFillColor(_ c: CGColor) { state.fill = c.components!.map(Double.init) }
	public func setStrokeColor(_ c: CGColor) { state.stroke = c.components!.map(Double.init) }
	public func setFillColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { state.fill = [Double(red), Double(green), Double(blue), Double(alpha)] }
	public func setStrokeColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { state.stroke = [Double(red), Double(green), Double(blue), Double(alpha)] }
	public func setLineWidth(_ w: CGFloat) { state.width = Double(w) }
	public func setLineCap(_ c: CGLineCap) { cap = c; pk_line_style(_handle, cap.rawValue, joined.rawValue) }
	public func setLineJoin(_ j: CGLineJoin) { joined = j; pk_line_style(_handle, cap.rawValue, joined.rawValue) }
	private var cap: CGLineCap { get { state.cap } set { state.cap = newValue } }
	private var joined: CGLineJoin { get { state.join } set { state.join = newValue } }
	public func setAlpha(_ a: CGFloat) { if saved.isEmpty { saveGState() }; pk_alpha(_handle, Double(a)) }
	public func translateBy(x: CGFloat, y: CGFloat) { pk_transform(_handle, 1, 0, 0, 1, Double(x), Double(y)) }
	public var _topDown: Bool { pk_top_down(_handle) }
	public func scaleBy(x: CGFloat, y: CGFloat) { pk_transform(_handle, Double(x), 0, 0, Double(y), 0, 0) }
	public func rotate(by r: CGFloat) { concatenate(CGAffineTransform(rotationAngle: r)) }
	public func concatenate(_ t: CGAffineTransform) { pk_transform(_handle, Double(t.a), Double(t.b), Double(t.c), Double(t.d), Double(t.tx), Double(t.ty)) }
	public func fill(_ r: CGRect) { pk_fill_rect(_handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height), state.fill) }
	public func stroke(_ r: CGRect) { let p = CGPath(rect: r); pk_stroke(_handle, p.steps, Int64(p.steps.count / 7), state.width, state.stroke) }
	public func fillEllipse(in r: CGRect) { let p = CGPath(ellipseIn: r); pk_fill(_handle, p.steps, Int64(p.steps.count / 7), state.fill, false) }
	public func strokeEllipse(in r: CGRect) { let p = CGPath(ellipseIn: r); pk_stroke(_handle, p.steps, Int64(p.steps.count / 7), state.width, state.stroke) }
	public func clip(to r: CGRect) { pk_clip_rect(_handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)) }
	var _path: CGPath { path }
	public func beginPath() { path = CGMutablePath() }
	public func move(to p: CGPoint) { path.move(to: p) }
	public func addLine(to p: CGPoint) { path.addLine(to: p) }
	public func addCurve(to p: CGPoint, control1: CGPoint, control2: CGPoint) { path.addCurve(to: p, control1: control1, control2: control2) }
	public func addQuadCurve(to p: CGPoint, control: CGPoint) { path.addQuadCurve(to: p, control: control) }
	public func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) { path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: clockwise) }
	public func addRect(_ r: CGRect) { path.addRect(r) }
	public func addEllipse(in r: CGRect) { path.addEllipse(in: r) }
	public func addPath(_ p: CGPath) { path.addPath(p) }
	public func closePath() { path.closeSubpath() }
	public func fillPath(using rule: CGPathFillRule = .winding) { pk_fill(_handle, path.steps, Int64(path.steps.count / 7), state.fill, rule == .evenOdd); beginPath() }
	public func strokePath() { pk_stroke(_handle, path.steps, Int64(path.steps.count / 7), state.width, state.stroke); beginPath() }
	public func clip(using rule: CGPathFillRule = .winding) { pk_clip(_handle, path.steps, Int64(path.steps.count / 7)); beginPath() }
	public var interpolationQuality: CGInterpolationQuality { get { state.quality } set { state.quality = newValue } }
	public func draw(_ i: CGImage, in r: CGRect, byTiling: Bool = false) { pk_image_hard(state.quality == .none); defer { pk_image_hard(false) }; _upright(r) { pk_image_draw(i._handle, _handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height), nil) }; _canvas?.out() }
	/// For what must not stand on its head: turns the space over around r while it is drawn.
	public func _upright(_ r: CGRect, _ body: () -> Void) {
		if !_up { body(); return }
		pk_save(_handle); pk_transform(_handle, 1, 0, 0, -1, 0, Double(r.minY + r.maxY)); body(); pk_restore(_handle)
	}
}
public func CGContextSetRGBFillColor(_ c: CGContext, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) { c.setFillColor(red: r, green: g, blue: b, alpha: a) }
public func CGContextFillRect(_ c: CGContext, _ r: CGRect) { c.fill(r) }
public let kCGLineCapButt = CGLineCap.butt, kCGLineCapRound = CGLineCap.round, kCGLineCapSquare = CGLineCap.square
public let kCGLineJoinMiter = CGLineJoin.miter, kCGLineJoinRound = CGLineJoin.round, kCGLineJoinBevel = CGLineJoin.bevel
