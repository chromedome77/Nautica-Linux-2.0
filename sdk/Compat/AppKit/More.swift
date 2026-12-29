// The rest of what programs ask of windows, the workspace, popovers and controllers.
import CPacific
import Foundation

public enum NSFocusRingType: UInt, Sendable { case `default`, none, exterior }
public struct _WindowMore { // kept and given back
	public var collectionBehavior: NSWindow.CollectionBehavior = [], toolbarStyle = NSWindow.ToolbarStyle.automatic, titlebarSeparatorStyle = NSTitlebarSeparatorStyle.automatic, animationBehavior = NSWindow.AnimationBehavior.default, tabbingMode = NSWindow.TabbingMode.automatic, tabbingIdentifier = ""
	public var ignoresMouseEvents = false, acceptsMouseMovedEvents = true, hidesOnDeactivate = false, isExcludedFromWindowsMenu = false, isRestorable = true, preventsApplicationTerminationWhenModal = true, canHide = true
	public var maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude), aspect = NSSize.zero, identifier: NSUserInterfaceItemIdentifier?, children: [NSWindow] = [], sheets: [NSWindow] = [], lights: [UInt: NSButton] = [:]
	var small = false // in the Dock
	public weak var parent: NSWindow?, sheetParent: NSWindow?
	public var sheetDone: ((NSApplication.ModalResponse) -> Void)?
}
public enum NSTitlebarSeparatorStyle: Int, Sendable { case automatic, none, line, shadow }
public enum NSWindowOrderingMode: Int, Sendable { case above = 1, below = -1, out = 0 }
extension NSWindow {
	public struct CollectionBehavior: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
		public static let canJoinAllSpaces = Self(rawValue: 1), moveToActiveSpace = Self(rawValue: 2), managed = Self(rawValue: 4), transient = Self(rawValue: 8), stationary = Self(rawValue: 16), participatesInCycle = Self(rawValue: 32), ignoresCycle = Self(rawValue: 64), fullScreenPrimary = Self(rawValue: 128), fullScreenAuxiliary = Self(rawValue: 256), fullScreenNone = Self(rawValue: 512), fullScreenAllowsTiling = Self(rawValue: 2048), fullScreenDisallowsTiling = Self(rawValue: 4096) }
	public enum ToolbarStyle: Int, Sendable { case automatic, expanded, preference, unified, unifiedCompact }
	public enum AnimationBehavior: Int, Sendable { case `default`, none = 2, documentWindow, utilityWindow, alertPanel }
	public enum TabbingMode: Int, Sendable { case automatic, preferred, disallowed }
	public enum ButtonType: UInt, Sendable { case closeButton, miniaturizeButton, zoomButton, toolbarButton, documentIconButton }
	public struct OcclusionState: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let visible = Self(rawValue: 2) }
	public nonisolated(unsafe) static var allowsAutomaticWindowTabbing = true

	public var collectionBehavior: CollectionBehavior { get { _more.collectionBehavior } set { _more.collectionBehavior = newValue } }
	public var toolbarStyle: ToolbarStyle { get { _more.toolbarStyle } set { _more.toolbarStyle = newValue } }
	public var titlebarSeparatorStyle: NSTitlebarSeparatorStyle { get { _more.titlebarSeparatorStyle } set { _more.titlebarSeparatorStyle = newValue } }
	public var animationBehavior: AnimationBehavior { get { _more.animationBehavior } set { _more.animationBehavior = newValue } }
	public var tabbingMode: TabbingMode { get { _more.tabbingMode } set { _more.tabbingMode = newValue } }
	public var tabbingIdentifier: String { get { _more.tabbingIdentifier } set { _more.tabbingIdentifier = newValue } }
	public var ignoresMouseEvents: Bool { get { _more.ignoresMouseEvents } set { _more.ignoresMouseEvents = newValue } }
	public var acceptsMouseMovedEvents: Bool { get { _more.acceptsMouseMovedEvents } set { _more.acceptsMouseMovedEvents = newValue } }
	public var hidesOnDeactivate: Bool { get { _more.hidesOnDeactivate } set { _more.hidesOnDeactivate = newValue } }
	public var isExcludedFromWindowsMenu: Bool { get { _more.isExcludedFromWindowsMenu } set { _more.isExcludedFromWindowsMenu = newValue } }
	public var isRestorable: Bool { get { _more.isRestorable } set { _more.isRestorable = newValue } }
	public var canHide: Bool { get { _more.canHide } set { _more.canHide = newValue } }
	public var identifier: NSUserInterfaceItemIdentifier? { get { _more.identifier } set { _more.identifier = newValue } }
	public var maxSize: NSSize { get { _more.maxSize } set { _more.maxSize = newValue; if newValue == minSize { _mayResize(false) } } }
	public var contentMaxSize: NSSize { get { maxSize } set { maxSize = newValue } }
	public var aspectRatio: NSSize { get { _more.aspect } set { _more.aspect = newValue } }
	public var contentAspectRatio: NSSize { get { _more.aspect } set { _more.aspect = newValue } }
	public var windowNumber: Int { NSApplication.shared.windows.firstIndex { $0 === self }.map { $0 + 1 } ?? -1 }
	public var occlusionState: OcclusionState { isVisible && !isMiniaturized ? .visible : [] }
	public var isMiniaturized: Bool { _handle.map { _ in _more.small } ?? false }
	public var inLiveResize: Bool { false }
	public var backingScaleFactor: CGFloat { _handle.map { CGFloat(pk_window_scale($0)) } ?? NSScreen.main?.backingScaleFactor ?? 1 }
	/// The part that the title bar doesn't cover.
	public var contentLayoutRect: NSRect { NSRect(origin: .zero, size: contentView?.frame.size ?? frame.size) }
	public var contentLayoutGuide: Any? { contentView }
	public func contentRect(forFrameRect r: NSRect) -> NSRect { NSRect(x: r.minX, y: r.minY, width: r.width, height: max(0, r.height - _barHeight)) }
	public func frameRect(forContentRect r: NSRect) -> NSRect { NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height + _barHeight) }
	// The desktop places windows. A program neither knows nor sets where they are.
	public func setFrameOrigin(_ p: NSPoint) {}
	public func setFrameTopLeftPoint(_ p: NSPoint) {}
	@discardableResult public func cascadeTopLeft(from p: NSPoint) -> NSPoint { p }
	@discardableResult public func setFrameUsingName(_ n: String) -> Bool { let known = UserDefaults.standard.string(forKey: "NSWindow Frame " + n) != nil; return setFrameAutosaveName(n) && known }
	public func saveFrame(usingName n: String) { UserDefaults.standard.set("\(Int(frame.width)) \(Int(frame.height))", forKey: "NSWindow Frame " + n) }
	public func convertToScreen(_ r: NSRect) -> NSRect { r }
	public func convertFromScreen(_ r: NSRect) -> NSRect { r }
	public func convertPoint(toScreen p: NSPoint) -> NSPoint { p }
	public func convertPoint(fromScreen p: NSPoint) -> NSPoint { p }
	public func makeKey() { if isVisible { orderFront(nil) } }
	public func makeMain() { makeKey() }
	public func performMiniaturize(_ sender: Any?) { if styleMask.contains(.miniaturizable) { miniaturize(sender) } }
	public func deminiaturize(_ sender: Any?) { orderFront(sender) }
	public func performZoom(_ sender: Any?) { if styleMask.contains(.resizable) { zoom(sender) } }
	public func performDrag(with e: NSEvent) { if let _handle { pk_window_drag(_handle) } }
	public func display() { _root?.needsDisplay = true }
	public func displayIfNeeded() {}
	public func layoutIfNeeded() { _root?.layoutSubtreeIfNeeded() }
	public func invalidateShadow() {}
	public func update() {}
	public func print(_ sender: Any?) { NSSound.beep() }
	/// A stand-in: hidden or not, the desktop draws the three buttons.
	public func standardWindowButton(_ b: ButtonType) -> NSButton? { if let b = _more.lights[b.rawValue] { return b }; let n = NSButton(frame: NSRect(x: 0, y: 0, width: 14, height: 16)); _more.lights[b.rawValue] = n; return n }
	public var parent: NSWindow? { _more.parent }
	public var childWindows: [NSWindow]? { _more.children.isEmpty ? nil : _more.children }
	public func addChildWindow(_ w: NSWindow, ordered: NSWindowOrderingMode) { _more.children.append(w); w._more.parent = self; if w._handle == nil { w._sheet(over: self) } }
	public func removeChildWindow(_ w: NSWindow) { _more.children.removeAll { $0 === w }; w._more.parent = nil }
	// ---- sheets
	public var sheets: [NSWindow] { _more.sheets }
	public var attachedSheet: NSWindow? { _more.sheets.first }
	public var sheetParent: NSWindow? { _more.sheetParent }
	public var isSheet: Bool { _more.sheetParent != nil }
	public func beginSheet(_ w: NSWindow, completionHandler done: ((NSApplication.ModalResponse) -> Void)? = nil) {
		_more.sheets.append(w); w._more.sheetParent = self; w._more.sheetDone = done
		w._sheet(over: self)
	}
	public func beginSheet(_ w: NSWindow) async -> NSApplication.ModalResponse { await withCheckedContinuation { c in beginSheet(w) { c.resume(returning: $0) } } }
	public func endSheet(_ w: NSWindow) { endSheet(w, returnCode: .stop) }
	public func endSheet(_ w: NSWindow, returnCode: NSApplication.ModalResponse) {
		guard _more.sheets.contains(where: { $0 === w }) else { return }
		_more.sheets.removeAll { $0 === w }
		let done = w._more.sheetDone; w._more.sheetDone = nil; w._more.sheetParent = nil
		w._quietly = true; w.close(); w._quietly = false
		done?(returnCode)
	}
}

/// A picture or a number on the app's icon in the Dock. The Dock here shows neither yet; the values are kept.
@MainActor @preconcurrency public final class NSDockTile: NSObject { public var badgeLabel: String?, showsApplicationBadge = true, contentView: NSView?, size = NSSize(width: 128, height: 128); public func display() {} }

@MainActor @preconcurrency open class NSWindowController: NSResponder {
	open var window: NSWindow? { didSet { window?.windowController = self } }
	open var contentViewController: NSViewController? { get { window?.contentViewController } set { window?.contentViewController = newValue } }
	open var shouldCascadeWindows = true
	open var windowFrameAutosaveName = "" { didSet { window?.setFrameAutosaveName(windowFrameAutosaveName) } }
	open weak var document: AnyObject?
	public init(window w: NSWindow?) { super.init(); window = w; w?.windowController = self; if w != nil { windowDidLoad() } }
	public convenience override init() { self.init(window: nil) }
	public required init?(coder: NSCoder) { return nil }
	open var isWindowLoaded: Bool { window != nil }
	open func loadWindow() {}
	open func windowWillLoad() {}
	open func windowDidLoad() {}
	open func showWindow(_ sender: Any?) { if window == nil { loadWindow() }; window?.makeKeyAndOrderFront(sender) }
	open func close() { window?.close() }
}

/// A window that points at something, and that goes away with a click beside it.
@MainActor @preconcurrency open class NSPopover: NSResponder, NSWindowDelegate {
	public enum Behavior: Int, Sendable { case applicationDefined, transient, semitransient }
	open var contentViewController: NSViewController?, behavior: Behavior = .applicationDefined, animates = true
	open var contentSize = NSSize.zero { didSet { shown?.setContentSize(contentSize) } }
	open weak var delegate: NSPopoverDelegate?
	open var appearance: NSAppearance?
	private var shown: NSWindow?
	open var isShown: Bool { shown != nil }
	public static let willShowNotification = Notification.Name("NSPopoverWillShowNotification"), didShowNotification = Notification.Name("NSPopoverDidShowNotification"), willCloseNotification = Notification.Name("NSPopoverWillCloseNotification"), didCloseNotification = Notification.Name("NSPopoverDidCloseNotification")
	public required init?(coder: NSCoder) { return nil }
	public override init() { super.init() }
	open func show(relativeTo r: NSRect, of v: NSView, preferredEdge e: NSRectEdge) {
		guard shown == nil, let over = v.window, let c = contentViewController else { return }
		let size = contentSize != .zero ? contentSize : c.preferredContentSize != .zero ? c.preferredContentSize : c.view.fittingSize.width > 0 ? c.view.fittingSize : c.view.frame.size
		let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered, defer: false), o = v._origin(), r = r == .zero ? v.bounds : r
		w.contentView = c.view; w.delegate = self; shown = w
		w._keys = { [weak self] e in if e.characters == "\u{1b}", let self, self.behavior != .applicationDefined { self.performClose(nil); return true }; return false }
		let n = Notification(name: NSPopover.willShowNotification, object: self); delegate?.popoverWillShow(n); NotificationCenter.default.post(n)
		w._popover(over: over, CGRect(x: o.x + r.minX, y: o.y + (v.isFlipped ? r.minY : v.frame.height - r.maxY), width: r.width, height: r.height), e == .maxX ? 2 : e == .minX ? 3 : (e == .maxY) == v.isFlipped ? 0 : 1) // a flipped view counts downwards
		let m = Notification(name: NSPopover.didShowNotification, object: self); delegate?.popoverDidShow(m); NotificationCenter.default.post(m)
	}
	open func performClose(_ sender: Any?) { if delegate?.popoverShouldClose(self) ?? true { close() } }
	open func close() { shown?.close() }
	public func windowShouldClose(_ sender: NSWindow) -> Bool { delegate?.popoverShouldClose(self) ?? true }
	public func windowWillClose(_ n: Notification) {
		if shown == nil { return }
		shown = nil
		let m = Notification(name: NSPopover.didCloseNotification, object: self); delegate?.popoverDidClose(m); NotificationCenter.default.post(m)
	}
}
@MainActor @preconcurrency public protocol NSPopoverDelegate: AnyObject { func popoverShouldClose(_ p: NSPopover) -> Bool; func popoverWillShow(_ n: Notification); func popoverDidShow(_ n: Notification); func popoverDidClose(_ n: Notification) }
extension NSPopoverDelegate { public func popoverShouldClose(_ p: NSPopover) -> Bool { true }; public func popoverWillShow(_ n: Notification) {}; public func popoverDidShow(_ n: Notification) {}; public func popoverDidClose(_ n: Notification) {} }

/// Another program, or this one. Programs here don't learn about each other, so only this one is in the list.
open class NSRunningApplication: NSObject, @unchecked Sendable {
	nonisolated(unsafe) public static let current = NSRunningApplication()
	public struct ActivationOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let activateAllWindows = Self(rawValue: 1), activateIgnoringOtherApps = Self(rawValue: 2) }
	open var localizedName: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName }
	open var bundleIdentifier: String? { Bundle.main.bundleIdentifier }
	open var bundleURL: URL? { Bundle.main.bundleURL }
	open var executableURL: URL? { Bundle.main.executableURL }
	open var processIdentifier: pid_t { getpid() }
	open var isActive: Bool { NSApplication.shared.isActive }
	open var isHidden: Bool { NSApplication.shared.isHidden }
	open var isTerminated: Bool { false }
	open var launchDate: Date? { NSRunningApplication.start }
	private static let start = Date()
	open var icon: NSImage? { NSApplication.shared.applicationIconImage }
	open var activationPolicy: NSApplication.ActivationPolicy { NSApplication.shared.activationPolicy() }
	@discardableResult open func activate(options: ActivationOptions = []) -> Bool { NSApplication.shared.activate(); return true }
	@discardableResult open func hide() -> Bool { NSApplication.shared.hide(nil); return true }
	@discardableResult open func unhide() -> Bool { NSApplication.shared.unhide(nil); return true }
	@discardableResult open func terminate() -> Bool { NSApplication.shared.terminate(nil); return true }
	@discardableResult open func forceTerminate() -> Bool { exit(0) }
	public static func runningApplications(withBundleIdentifier id: String) -> [NSRunningApplication] { id == Bundle.main.bundleIdentifier ? [current] : [] }
}
extension NSWorkspace {
	public static let didWakeNotification = Notification.Name("NSWorkspaceDidWakeNotification"), willSleepNotification = Notification.Name("NSWorkspaceWillSleepNotification"), screensDidSleepNotification = Notification.Name("NSWorkspaceScreensDidSleepNotification"), screensDidWakeNotification = Notification.Name("NSWorkspaceScreensDidWakeNotification"), didActivateApplicationNotification = Notification.Name("NSWorkspaceDidActivateApplicationNotification"), didLaunchApplicationNotification = Notification.Name("NSWorkspaceDidLaunchApplicationNotification"), didTerminateApplicationNotification = Notification.Name("NSWorkspaceDidTerminateApplicationNotification"), activeSpaceDidChangeNotification = Notification.Name("NSWorkspaceActiveSpaceDidChangeNotification")
	private static let center = NotificationCenter()
	public var notificationCenter: NotificationCenter { NSWorkspace.center }
	public var runningApplications: [NSRunningApplication] { [.current] }
	public var frontmostApplication: NSRunningApplication? { NSApplication.shared.isActive ? .current : nil }
	public var menuBarOwningApplication: NSRunningApplication? { frontmostApplication }
	public var accessibilityDisplayShouldReduceMotion: Bool { false }
	public var accessibilityDisplayShouldReduceTransparency: Bool { false }
	public var accessibilityDisplayShouldIncreaseContrast: Bool { false }
	public final class OpenConfiguration: NSObject, @unchecked Sendable { public var activates = true, arguments: [String] = [], environment: [String: String] = [:], hides = false, createsNewApplicationInstance = false, addsToRecentItems = true }
	/// The bundle of an app in the Applications folders.
	public func urlForApplication(withBundleIdentifier id: String) -> URL? {
		for folder in ["\(NSHomeDirectory())/Applications", "/Applications"] {
			for n in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where n.hasSuffix(".app") { let u = URL(fileURLWithPath: folder + "/" + n); if Bundle(url: u)?.bundleIdentifier == id { return u } }
		}
		return nil
	}
	public func urlForApplication(toOpen u: URL) -> URL? { nil }
	public func openApplication(at u: URL, configuration: OpenConfiguration, completionHandler done: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) {
		let p = Process(); p.executableURL = Bundle(url: u)?.executableURL ?? u; p.arguments = configuration.arguments
		if !configuration.environment.isEmpty { p.environment = ProcessInfo.processInfo.environment.merging(configuration.environment) { $1 } }
		do { try p.run(); done?(nil, nil) } catch { done?(nil, error) }
	}
	public func open(_ urls: [URL], withApplicationAt app: URL, configuration: OpenConfiguration, completionHandler done: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) { let c = configuration; c.arguments += urls.map { $0.isFileURL ? $0.path : $0.absoluteString }; openApplication(at: app, configuration: c, completionHandler: done) }
	public func open(_ u: URL, configuration: OpenConfiguration, completionHandler done: (@Sendable (NSRunningApplication?, Error?) -> Void)? = nil) { _ = open(u); done?(nil, nil) }
	@discardableResult public func openFile(_ path: String) -> Bool { open(URL(fileURLWithPath: path)) }
	public func icon(forFile path: String) -> NSImage { var folder: ObjCBool = false; _ = FileManager.default.fileExists(atPath: path, isDirectory: &folder); return NSImage(systemSymbolName: folder.boolValue ? "folder.fill" : "doc", accessibilityDescription: nil) ?? NSImage() }
	public func icon(forFileType t: String) -> NSImage { NSImage(systemSymbolName: t == "public.folder" ? "folder.fill" : "doc", accessibilityDescription: nil) ?? NSImage() }
	/// Puts files into the Trash.
	public func recycle(_ urls: [URL], completionHandler done: (@Sendable ([URL: URL], Error?) -> Void)? = nil) {
		var moved: [URL: URL] = [:]
		do { for u in urls { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/gio"); p.arguments = ["trash", "--", u.path]; try p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { throw CocoaError(.fileWriteNoPermission) }; moved[u] = u }; done?(moved, nil) } catch { done?(moved, error) }
	}
	public func desktopImageURL(for s: NSScreen) -> URL? { nil }
}

/// Short sounds: the system's by name, or a file. PipeWire plays them.
open class NSSound: NSObject, @unchecked Sendable {
	public static func beep() { pk_sound_bell() }
	private let file: String; private var playing: Process?
	open var volume: Float = 1, loops = false, name: String?
	open weak var delegate: AnyObject?
	public init?(named n: String) { guard let f = ["\(Bundle.main.resourcePath ?? "")/\(n).aiff", "\(Bundle.main.resourcePath ?? "")/\(n).wav", "/usr/share/sounds/pacific/stereo/\(n.lowercased()).oga", "/usr/share/sounds/freedesktop/stereo/\(["Glass": "complete", "Ping": "message", "Pop": "message", "Tink": "message-new-instant", "Hero": "complete", "Basso": "dialog-warning", "Sosumi": "dialog-error"][n] ?? n.lowercased()).oga"].first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }; file = f; name = n }
	public init?(contentsOf u: URL, byReference: Bool) { guard FileManager.default.fileExists(atPath: u.path) else { return nil }; file = u.path }
	public init?(contentsOfFile p: String, byReference: Bool) { guard FileManager.default.fileExists(atPath: p) else { return nil }; file = p }
	open var isPlaying: Bool { playing?.isRunning ?? false }
	@discardableResult open func play() -> Bool { if isPlaying { return false }; let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pw-play"); p.arguments = ["--volume", String(volume), file]; p.standardError = FileHandle.nullDevice; playing = p; return (try? p.run()) != nil }
	@discardableResult open func stop() -> Bool { playing?.terminate(); playing = nil; return true }
}

extension NSAlert {
	/// With something of the app's own in it, or with the box for “don't show again”, it is a window of its own.
	func _own() -> NSApplication.ModalResponse {
		let names = buttons.isEmpty ? [addButton(withTitle: "OK")] : buttons, wide = max(300, (accessoryView?.frame.width ?? 0) + 48)
		let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: wide, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
		final class Page: NSView { override var isFlipped: Bool { true } }
		let page = Page(frame: .zero); var y: CGFloat = 20
		func put(_ v: NSView, _ width: CGFloat?) { if let width { v.frame.size.width = width }; v.frame.origin = NSPoint(x: ((wide - v.frame.width) / 2).rounded(), y: y); page.addSubview(v); y += v.frame.height + 10 }
		func text(_ s: String, _ f: NSFont) { if s.isEmpty { return }; let t = NSTextField(wrappingLabelWithString: s); t.font = f; t.alignment = .center; t.frame.size = NSSize(width: wide - 48, height: ceil(NSAttributedString(string: s, attributes: [.font: f]).boundingRect(with: NSSize(width: wide - 48, height: 1000), options: .usesLineFragmentOrigin).height) + 2); put(t, nil) }
		text(messageText, .boldSystemFont(ofSize: 13)); text(informativeText, .systemFont(ofSize: 11))
		if let a = accessoryView { put(a, nil) }
		if showsSuppressionButton, let b = suppressionButton { b.sizeToFit(); put(b, nil) }
		y += 4
		final class Press { let code: Int; init(_ c: Int) { code = c }; func go() { NSApplication.shared.stopModal(withCode: .init(rawValue: code)) } }
		let presses = names.indices.map { Press(1000 + $0) }
		if names.count == 2 { // side by side, the first on the right
			let each = (wide - 48 - 8) / 2
			for (n, b) in names.enumerated() { b.sizeToFit(); b.frame = NSRect(x: n == 0 ? 24 + each + 8 : 24, y: y, width: each, height: b.frame.height); page.addSubview(b) }
			y += names[0].frame.height + 10
		} else { for b in names { b.sizeToFit(); put(b, wide - 48) } }
		for (b, p) in zip(names, presses) { b.target = p; b.action = Selector(Press.go) }
		w.contentView = page; w.setContentSize(NSSize(width: wide, height: y + 10)); w._mayClose = false; w._isAlert = true
		let r = NSApplication.shared.runModal(for: w)
		accessoryView?.removeFromSuperview(); w._mayClose = true; w._quietly = true; w.close()
		return r
	}
}

extension NSViewController {
	public var parent: NSViewController? { _parent }
	public func addChild(_ c: NSViewController) { insertChild(c, at: children.count) }
	public func removeFromParent() { parent?.children.removeAll { $0 === self }; _parent = nil }
	public func insertChild(_ c: NSViewController, at n: Int) { children.insert(c, at: n); c._parent = self }
	public func presentAsSheet(_ c: NSViewController) { let w = NSWindow(contentViewController: c); if c.preferredContentSize != .zero { w.setContentSize(c.preferredContentSize) }; view.window?.beginSheet(w); c.presentingViewController = self; presentedViewControllers = (presentedViewControllers ?? []) + [c] }
	public func presentAsModalWindow(_ c: NSViewController) { let w = NSWindow(contentViewController: c); w.title = c.title ?? ""; c.presentingViewController = self; _ = NSApplication.shared.runModal(for: w) }
	public func present(_ c: NSViewController, asPopoverRelativeTo r: NSRect, of v: NSView, preferredEdge e: NSRectEdge, behavior b: NSPopover.Behavior) { let p = NSPopover(); p.contentViewController = c; p.behavior = b; c._popover = p; p.show(relativeTo: r, of: v, preferredEdge: e) }
	public func dismiss(_ c: NSViewController) { if let w = c.view.window { if let s = w.sheetParent { s.endSheet(w) } else { w.close() } }; c._popover?.close(); c._popover = nil; c.presentingViewController = nil; presentedViewControllers?.removeAll { $0 === c } }
	public func dismiss(_ sender: Any?) { if let p = presentingViewController { p.dismiss(self) } else { view.window?.close() } }
}
