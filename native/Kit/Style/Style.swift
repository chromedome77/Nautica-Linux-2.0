// Shared drawing and interaction metrics in logical pixels.
/// The surfaces of a colored window. Text keeps the ink of the appearance, so every tone has to read well with it.
public struct Tone: Sendable {
  public let page, window, surface, key, edge, line, dim: Int
  public init(_ page: Int, _ window: Int, _ surface: Int, _ key: Int, _ edge: Int, _ line: Int, _ dim: Int) {
    (self.page, self.window, self.surface, self.key, self.edge, self.line, self.dim) = (page, window, surface, key, edge, line, dim)
  }
}
public struct Palette {
  public let dark: Bool, tone: Tone?
  public init(dark: Bool, tone: Tone? = nil) { self.dark = dark; self.tone = tone }
  public func frameTheme(contrast: Bool) -> String {
    dark ? (contrast ? "PacificNativeDarkContrast" : "PacificNativeDark")
         : (contrast ? "PacificNativeLightContrast" : "PacificNativeLight")
  }
  public func secondaryText(contrast: Bool) -> Color {
    contrast ? Color(dark ? 0xd4d4df : 0x44444c) : dim
  }
  public var window: Color { tone.map { Color($0.window) } ?? (dark ? Color(0x242428) : Color(0xf4f4f6)) }
  public var bar: Color { tone.map { Color($0.window) } ?? (dark ? Color(0x2c2c31) : Color(0xf4f4f6)) }
  public var pane: Color { tone.map { Color($0.page) } ?? (dark ? Color(0x1d1d20) : Color(0xffffff)) }
  public var side: Color { dark ? Color(0x26262c, 0.6) : Color(0xecedf2, 0.66) }
  public var text: Color { dark ? Color(0xf2f2f5) : Color(0x1e1f24) }
  public var dim: Color { tone.map { Color($0.dim) } ?? (dark ? Color(0xa3a3ac) : Color(0x6a6b74)) }
  public var line: Color { tone.map { Color($0.line) } ?? (dark ? Color(0x3c3c42) : Color(0xd9d9de)) }
  public var field: Color { tone.map { Color($0.page) } ?? (dark ? Color(0x1a1a1d) : Color(0xffffff)) }
  public var key: Color { tone.map { Color($0.key) } ?? (dark ? Color(0x56565d) : Color(0xffffff)) }
  public var keyline: Color { tone.map { Color($0.edge) } ?? (dark ? Color(0x606067) : Color(0xcdcdd3)) }
  public var fill: Color { dark ? Color(0xffffff, 0.11) : Color(0x1e1e2c, 0.09) }
  public var stripe: Color { dark ? Color(0x252529) : Color(0xf5f5f8) }
  public var card: Color { tone.map { Color($0.surface) } ?? (dark ? Color(0x2d2d32) : Color(0xffffff)) }
  public var menu: Color { dark ? Color(0x24242a, 0.58) : Color(0xf6f6fa, 0.62) }
  public var menuline: Color { dark ? Color(0xffffff, 0.2) : Color(0x000000, 0.16) }
  public var glass: Color { dark ? Color(0x222228, 0.56) : Color(0xf6f6fa, 0.6) }
  public var acrylic: Color { dark ? Color(0x0d0d11, 0.63) : Color(0xfcfcff, 0.51) }
  public var tile: Color { dark ? Color(0xffffff, 0.1) : Color(0xffffff, 0.78) }
  public var track: Color { tone.map { Color($0.edge) } ?? (dark ? Color(0x55555c) : Color(0xd4d4da)) }
  public var alert: Color { pane }
  public var s_page: Color { dark ? Color(0x232325) : Color(0xededec) }
  public var s_group: Color { tone.map { Color($0.window) } ?? (dark ? Color(0x2a2a2c) : Color(0xe9e9e8)) }
  public var s_line: Color { tone.map { Color($0.line) } ?? (dark ? Color(0x39393b) : Color(0xdededd)) }
  public var s_search: Color { dark ? Color(0xffffff, 0.07) : Color(0x000000, 0.06) }
  public var center: Color { dark ? Color(0x18181b, 0.5) : Color(0xe8e8eb, 0.4) }
  public var center_line: Color { dark ? Color(0xffffff, 0.18) : Color(0xffffff, 0.3) }
  public var module: Color { dark ? Color(0xffffff, 0.09) : Color(0xffffff, 0.36) }
  public var ring: Color { dark ? Color(0x000000, 0.75) : Color(0x000000, 0.28) }
  public var chosen: Color { dark ? Color(0xffffff, 0.13) : Color(0x000000, 0.05) }
  public var chosen_back: Color { dark ? Color(0xffffff, 0.05) : Color(0x000000, 0.03) }
  public var f_side: Color { dark ? Color(0x2a2a29, 0.82) : Color(0xe2e2e1, 0.88) }
  public var f_edge: Color { dark ? Color(0x000000) : Color(0xd3d2d1) }
  public var f_on: Color { dark ? Color(0xffffff, 0.14) : Color(0x000000, 0.11) }
  public var f_off: Color { dark ? Color(0xffffff, 0.08) : Color(0x000000, 0.07) }
  public var f_head: Color { dark ? Color(0x858583) : Color(0xa1a09f) }
  public var f_ink: Color { dark ? Color(0xe1e1de) : Color(0x434342) }
  public var f_title: Color { dark ? Color(0xdededc) : Color(0x4d4d4d) }
  public var f_tool: Color { dark ? Color(0xaeaeac) : Color(0x737373) }
  public var f_box: Color { dark ? Color(0xffffff, 0.15) : Color(0x000000, 0.1) }
  public var f_rule: Color { dark ? Color(0x3d3d3c) : Color(0xe3e3e3) }
  public var f_search: Color { dark ? Color(0xffffff, 0.06) : Color(0xffffff) }
  public var notice: Color { dark ? Color(0x2a2a29, 0.66) : Color(0xfafaf8, 0.6) }
  public var notice_line: Color { dark ? Color(0xffffff, 0.16) : Color(0xffffff, 0.3) }
  public var widget: Color { dark ? Color(0x1e1e1f) : Color(0xffffff) }
  public var widget_line: Color { dark ? Color(0xffffff, 0.09) : Color(0x000000, 0.04) }
  public var about_ink: Color { dark ? Color(0xf6f7f9) : Color(0x14202c) }
  public var about_value: Color { dark ? Color(0xeceeef) : Color(0x1b2732) }
  public var about_key: Color { dark ? Color(0xa6abb2) : Color(0x56646f) }
  public var about_accent: Color { dark ? Color(0x7bd8e4) : Color(0x0a7587) }
  public var about_rule: Color { dark ? Color(0x34383e) : Color(0xcfdbe2) }
  public var about_row: Color { dark ? Color(0x262a30) : Color(0xdee7ec) }
  public var about_from: Color { dark ? Color(0x133543) : Color(0xc5e7ed) }
  public var about_mid: Color { dark ? Color(0x194552) : Color(0xb3dfe7) }
  public var about_to: Color { dark ? Color(0x11303d) : Color(0xc9e8ee) }
  public var about_rim: Color { dark ? Color(0x24586a) : Color(0x93cbd6) }
  public var about_press: Color { dark ? Color(0xeef6f7) : Color(0x0d4451) }
  public var calc: Color { dark ? Color(0x282828) : Color(0xececee) }
  public var calc_digit: Color { dark ? Color(0x626262) : Color(0xffffff) }
  public var calc_more: Color { dark ? Color(0x4a4a4a) : Color(0xdfdfe3) }
  public var calc_tool: Color { dark ? Color(0x939393) : Color(0xc9c9cf) }
  public var calc_ink: Color { dark ? Color(0xffffff) : Color(0x1d1d20) }
  public var calc_round: Color { dark ? Color(0x454545) : Color(0xfafafb) }
  public var wide: Color { dark ? Color(0x29292b) : Color(0xeeeeef) }
  public var wide_digit: Color { dark ? Color(0x414143) : Color(0xffffff) }
  public var wide_tool: Color { dark ? Color(0x626264) : Color(0xc9c9cd) }
  public var wide_ink: Color { dark ? Color(0xffffff) : Color(0x222222) }
  public var wide_dim: Color { dark ? Color(0xaaaaaa) : Color(0x777777) }
  public var old_display: Color { dark ? Color(0x2b2d2f) : Color(0x4c4c4c) }
  public var old_panel: Color { dark ? Color(0x36383a) : Color(0x565656) }
  public var old_digit: Color { dark ? Color(0x5f6062) : Color(0xe0e0e0) }
  public var old_tool: Color { dark ? Color(0x3f4143) : Color(0xd6d6d6) }
  public var old_line: Color { dark ? Color(0x2b2d2f) : Color(0x8e8e8e) }
  public var old_ink: Color { dark ? Color(0xffffff, 0.87) : Color(0x000000) }
  public var old_sign: Color { dark ? Color(0xff9f0a) : Color(0xff9500) }
  public var old_switch: Color { dark ? Color(0x5f6062) : Color(0x888888) }
  public var old_switch_on: Color { dark ? Color(0xb9babb) : Color(0xd3d3d3) }
  public var old_switch_ink: Color { dark ? Color(0x2b2d2f) : Color(0x4c4c4c) }
  public func accent(_ name: String) -> Int {
    switch name {
    case "blue": return dark ? 0x0a7aff : 0x0a7aff
    case "purple": return dark ? 0xa550a7 : 0x953d96
    case "pink": return dark ? 0xf74f9e : 0xf74f9e
    case "red": return dark ? 0xff5257 : 0xe0383e
    case "orange": return dark ? 0xf7821b : 0xf7821b
    case "yellow": return dark ? 0xffc600 : 0xffc726
    case "green": return dark ? 0x62ba46 : 0x62ba46
    case "slate": return dark ? 0x8c8c8c : 0x989898
    default: return 0x0a7aff
    }
  }
}
public enum Metric {
  public static let titleLight = 12
  public static let titlePitch = 20
  public static let titleInset = 11
  public static let titleHeight = 34
  public static let titleUnified = 52
  public static let titleRadius = 10
  public static let dockGap = 2
  public static let dockPad = 3
  public static let dockFloor = 6
  /// The Dock beside a full-screen window of another app: one strip along its edge.
  public static let dockSlim = 26
  public static let dockDivider = 12
  public static let dockMarker = 3
  public static func dockDepth(_ size:Int)->Int {size+2*dockPad+dockMarker}
  public static let dockLabel = 38
  public static let dockGrow = 1.62
  public static let aboutWidth = 456
  public static let aboutHeight = 582
  public static let aboutInset = 27
  public static let aboutKey = 51
  public static let aboutValue = 204
  public static let photoSize = 148
  public static let widgetSize = 164
  public static let widgetGap = 16
  public static let widgetEdge = 16
  public static let widgetColumn = 20.1
  public static let widgetStep = 20.4
  public static let widgetWeek = 58.2
  public static let widgetDown = 17.1
  public static let controlWide = 298
  public static let controlSide = 144
  public static let controlSmall = 67
  public static let controlAir = 10
  public static let controlCircle = 28
  public static let controlPanel = 16
  public static let statusWidths = ["Screenshot": 38, "Focus": 35, "Bluetooth": 31, "Sound": 39, "Network": 38, "Search": 35, "Control Center": 35]
  public static let barHeight = 30
  public static let barInset = 8
  public static let windowRadius = 10
  public static let sidebarHeight = 32
  public static let settingsRow = 28
  public static let settingsRadius = 5
  public static let finderRow = 28
  public static let finderHead = 30
  public static let wallpaperRadius = 13
  public static let wallpaperPadding = 13
  public static let wallpaperTitle = 19
  public static let keyRadius = 12
  public static let calcRadius = 20
  public static let resultHeight = 42
  public static let switchWidth = 26
  public static let switchHeight = 15
  public static let groupRadius = 6
  public static let rowHeight = 26
  public static let rowPadding = 9
  public static let buttonRadius = 6
}
