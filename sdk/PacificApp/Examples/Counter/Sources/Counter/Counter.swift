import PacificApp
import SwiftUI

struct Count: WindowModel {
    enum Action { case add, subtract, clear }
    var value = 0
    var commands: [AppCommand<Action>] {
        [AppCommand(.add, "Add One", shortcut: "i", primary: true),
         AppCommand(.subtract, "Subtract One", shortcut: "d", enabled: value > 0),
         AppCommand(.clear, "Reset", shortcut: "r", enabled: value > 0)]
    }
    mutating func perform(_ action: Action) {
        switch action {
        case .add: value += 1
        case .subtract: value -= 1
        case .clear: value = 0
        }
    }
}

@main struct Counter: PacificApplication {
    static let identity = AppIdentity("Counter", identifier: "local.swift.PacificCounter",
                                      developer: "User 0101 + Codex", version: "1.0.0", build: 1)
    static func makeModel() -> Count { Count() }

    static func content(_ window: WindowSession<Count>) -> some View {
        VStack(spacing: 18) {
            Text(String(window.model.value)).font(.largeTitle)
            HStack {
                window.button(.clear)
                window.button(.subtract)
                window.button(.add)
            }
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
