@_exported import Combine
import Foundation

public struct Animation { public init() {} }
@discardableResult
public func withAnimation<T>(_ animation: Animation? = nil, _ body: () throws -> T) rethrows -> T { try body() }

public struct Color: Equatable, Sendable {
    let id: String
    public init(hex: UInt32) { id = "\(hex)" }
    public init(light: UInt32, dark: UInt32) { id = "\(light) \(dark)" }
    init(_ name: String) { id = name }
    public static let red = Color("red"), blue = Color("blue"), green = Color("green"), purple = Color("purple")
    public static let cyan = Color("cyan"), yellow = Color("yellow"), pink = Color("pink"), gray = Color("gray")
}
