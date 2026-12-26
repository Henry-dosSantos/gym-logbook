import Foundation
@_exported import Observation

// Only what the model uses of Apple's Combine.

public protocol Publisher<Output, Failure> {
    associatedtype Output
    associatedtype Failure: Error
    func watch(_ receive: @escaping (Output) -> Void) -> AnyCancellable
}

public final class AnyCancellable {
    private var stop: (() -> Void)?
    public init(_ stop: @escaping () -> Void) { self.stop = stop }
    public func cancel() { stop?(); stop = nil }
    deinit { cancel() }
}

public final class PassthroughSubject<Output, Failure: Error>: Publisher {
    private var watchers: [Int: (Output) -> Void] = [:]
    private var next = 0
    public init() {}
    public func watch(_ receive: @escaping (Output) -> Void) -> AnyCancellable {
        next += 1
        let id = next
        watchers[id] = receive
        return AnyCancellable { [weak self] in self?.watchers[id] = nil }
    }
    public func send(_ value: Output) { for id in watchers.keys.sorted() { watchers[id]?(value) } }
}

extension PassthroughSubject where Output == Void {
    public func send() { send(()) }
}

public typealias ObservableObjectPublisher = PassthroughSubject<Void, Never>

public struct Merged<A: Publisher, B: Publisher>: Publisher where A.Output == B.Output, A.Failure == B.Failure {
    let a: A, b: B
    public typealias Output = A.Output
    public typealias Failure = A.Failure
    public func watch(_ receive: @escaping (Output) -> Void) -> AnyCancellable {
        let x = a.watch(receive), y = b.watch(receive)
        return AnyCancellable { x.cancel(); y.cancel() }
    }
}

extension Publisher {
    public func merge<P: Publisher>(with other: P) -> Merged<Self, P> where P.Output == Output, P.Failure == Failure {
        Merged(a: self, b: other)
    }
    public func sink(_ receive: @escaping (Output) -> Void) -> AnyCancellable { watch(receive) }
}

public protocol ObservableObject: AnyObject {}

private final class Publishers: @unchecked Sendable {
    static let all = Publishers()
    private var made: [ObjectIdentifier: ObservableObjectPublisher] = [:]
    private let lock = NSLock()
    func of(_ object: AnyObject) -> ObservableObjectPublisher {
        lock.lock()
        defer { lock.unlock() }
        let id = ObjectIdentifier(object)
        if let known = made[id] { return known }
        let new = ObservableObjectPublisher()
        made[id] = new
        return new
    }
}

extension ObservableObject {
    public var objectWillChange: ObservableObjectPublisher { Publishers.all.of(self) }
}

@propertyWrapper
public struct Published<Value> {
    private var value: Value
    public init(wrappedValue: Value) { value = wrappedValue }
    @available(*, unavailable) public var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }
    public static subscript<Owner: ObservableObject>(
        _enclosingInstance owner: Owner,
        wrapped _: ReferenceWritableKeyPath<Owner, Value>,
        storage storage: ReferenceWritableKeyPath<Owner, Published<Value>>
    ) -> Value {
        get { owner[keyPath: storage].value }
        set {
            owner.objectWillChange.send()
            owner[keyPath: storage].value = newValue
        }
    }
}
