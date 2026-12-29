import AppKit
import SwiftUI

extension WindowSession {
    /// Both controls use the same query and page. A stale page must not apply to a new result set.
    @ViewBuilder public func results<Item, Content: View>(
        _ title: String, items: [Item], page: WritableKeyPath<Model, ResultPage>,
        matching: (Item, String) -> Bool, @ViewBuilder content: (ArraySlice<Item>) -> Content
    ) -> some View {
        let state = model[keyPath: page]
        let visible = state.query.isEmpty ? items : items.filter { matching($0, state.query) }
        let end = state.last(visible.count)
        let current = min(state.index, end)
        let stamp = revision
        TextField(title, text: binding(page.appending(path: \.query))).textFieldStyle(.roundedBorder)
        content(state.slice(visible))
        if end > 0 {
            HStack {
                Button("Previous") {
                    guard stamp == self.revision else { return }
                    self.update { $0[keyPath: page].move(forward: false, count: visible.count) }
                }.disabled(current == 0)
                Text("\(current+1) of \(end+1)")
                Button("Next") {
                    guard stamp == self.revision else { return }
                    self.update { $0[keyPath: page].move(forward: true, count: visible.count) }
                }.disabled(current == end)
            }
        }
    }

    public func choice<ID: Hashable>(_ title: String, id: ID, selection: WritableKeyPath<Model, Set<ID>>,
                                     enabled: Bool = true) -> some View {
        let stamp = revision
        let selected = model[keyPath: selection].contains(id)
        return Button((selected ? "Deselect " : "Select ") + title) {
            guard enabled, stamp == self.revision else { return }
            self.update { model in
                if selected { model[keyPath: selection].remove(id) }
                else { model[keyPath: selection].insert(id) }
            }
        }.disabled(!enabled)
    }
}
