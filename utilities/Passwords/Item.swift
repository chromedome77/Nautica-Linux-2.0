import Foundation
struct Item: Codable, Identifiable {
    let id, label, collection: String
    let locked, owned: Bool
    let modified: UInt64
}
