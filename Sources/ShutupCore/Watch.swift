import Foundation

/// Tells about every change of a property, for as long as the watch is kept.
///
/// It keeps the object too. An observation alone does not, and macOS crashes the app when an observed object such as an
/// `NSRunningApplication` is gone.
public final class Watch<Object: NSObject> {
    public let object: Object
    private let observation: NSKeyValueObservation

    public init<Value>(_ object: Object, _ property: KeyPath<Object, Value>, changed: @escaping @Sendable (Object) -> Void) {
        self.object = object
        observation = object.observe(property) { object, _ in changed(object) }
    }

    deinit { observation.invalidate() }
}
