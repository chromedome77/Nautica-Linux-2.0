import SwiftUI
import AppKit
import CPacific
import Glibc

/// A public status message. Never pass credentials, document contents or private error details.
public struct PacificStatus: View {
    private let text: String
    private let lines: Int

    public init(_ text: String, lines: Int = 2) {
        self.text = text
        self.lines = lines
    }

    public var body: some View {
        Text(text).lineLimit(lines).foregroundStyle(.secondary).background(StatusPeer(text: text))
    }
}

private struct StatusPeer: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> StatusView { StatusView(frame: .zero) }
    func updateNSView(_ view: StatusView, context: Context) { view.update(text) }
}

private final class StatusView: NSView {
    private let peer = StatusBinding()
    private var last: String?
    func update(_ text: String) {
        if text != last { peer?.name(text); last = text }
    }

    override func layout() {
        super.layout()
        guard let peer, _controls.first?.frame != bounds else { return }
        var status = _NativeControl(key: 1, kind: Int32(PK_FOREIGN), frame: bounds)
        status.widget = peer.widget
        _controls = [status]
    }
}

// The installed Swift-only converter does not build C targets. Borrow the platform
// libraries already loaded by AppKit. A missing peer leaves the SwiftUI label intact.
private final class StatusBinding {
    typealias Pointer = UnsafeMutableRawPointer
    typealias SetName = @convention(c) (Pointer, UnsafePointer<CChar>) -> Void
    typealias Release = @convention(c) (Pointer) -> Void
    let widget: Pointer
    private let accessible: Pointer
    private let setName: SetName
    private let release: Release

    init?() {
        func api<F>(_ name: String, _: F.Type) -> F? {
            guard let symbol = dlsym(nil, name) else { return nil }
            return unsafeBitCast(symbol, to: F.self)
        }
        guard let create = api("gtk_drawing_area_new", (@convention(c) () -> Pointer).self),
              let own = api("g_object_ref_sink", (@convention(c) (Pointer) -> Pointer).self),
              let release = api("g_object_unref", Release.self),
              let windowed = api("gtk_widget_set_has_window", (@convention(c) (Pointer, Int32) -> Void).self),
              let show = api("gtk_widget_show", (@convention(c) (Pointer) -> Void).self),
              let object = api("gtk_widget_get_accessible", (@convention(c) (Pointer) -> Pointer).self),
              let role = api("atk_role_for_name", (@convention(c) (UnsafePointer<CChar>) -> Int32).self),
              let setRole = api("atk_object_set_role", (@convention(c) (Pointer, Int32) -> Void).self),
              let setName = api("atk_object_set_name", SetName.self) else { return nil }
        self.release = release
        self.setName = setName
        widget = own(create())
        windowed(widget, 0)
        accessible = object(widget)
        setRole(accessible, role("statusbar"))
        show(widget)
    }
    func name(_ value: String) { setName(accessible, value) }
    deinit { release(widget) }
}
