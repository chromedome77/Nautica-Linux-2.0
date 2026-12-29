// Names of pictures and colours in an asset catalog, as Xcode generates them.
import Foundation

public struct ImageResource: Hashable, @unchecked Sendable {
	public let _name: String
	public let _bundle: Bundle
	public init(name: String, bundle: Bundle) { _name = name; _bundle = bundle }
}
public struct ColorResource: Hashable, @unchecked Sendable {
	public let _name: String
	public let _bundle: Bundle
	public init(name: String, bundle: Bundle) { _name = name; _bundle = bundle }
}
