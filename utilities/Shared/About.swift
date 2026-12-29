import AppKit

@MainActor func about() {
    NSApp.orderFrontStandardAboutPanel(options:[
        .applicationName: Product.name, .applicationVersion: Product.version + " (build " + Product.build + ")",
        .init(rawValue:"Copyright"):Product.developer,
        .credits:NSAttributedString(string:Product.credit)
    ])
}

import SwiftUI
struct Primary: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action:action) {
            Text(title).font(.system(size:13,weight:.semibold)).foregroundColor(.white)
                .padding(.horizontal,14).padding(.vertical,7).background(Color.blue).cornerRadius(8)
        }.buttonStyle(.plain).opacity(enabled ? 1 : 0.52)
    }
}
