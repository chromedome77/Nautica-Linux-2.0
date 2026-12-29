import PacificApp
import SwiftUI
import Foundation

struct ListModel: WindowModel {
    enum Action { case add, remove }
    var draft = ""
    var items: [String] = []
    var commands: [AppCommand<Action>] {
        [AppCommand(.add, "Add Item", shortcut: "i", enabled: !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, primary: true),
         AppCommand(.remove, "Remove Last", shortcut: "d", enabled: !items.isEmpty)]
    }
    mutating func perform(_ action: Action) {
        switch action {
        case .add: items.append(draft); draft = ""
        case .remove: items.removeLast()
        }
    }
}

@main struct Checklist: PacificApplication {
    static let identity = AppIdentity("Checklist", identifier: "local.swift.PacificChecklist",
                                      developer: "User 0101 + Codex", version: "1.0.0", build: 1)
    static func makeModel() -> ListModel { ListModel() }

    static func content(_ window: WindowSession<ListModel>) -> some View {
        let items = window.model.items
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("New item", text: window.binding(\.draft))
                window.button(.add)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading) {
                    ForEach(items.indices, id: \.self) { index in
                        Text(items[index])
                    }
                }
            }
            HStack { Text("\(items.count) items"); Spacer(); window.button(.remove) }
        }.padding(20)
    }
}
