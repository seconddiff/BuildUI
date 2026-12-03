import os

/// A value that several screens read, and are told about when it changes.
///
/// Stores keep their shared data in it. Reading and changing it is safe from any thread, and every
/// listener gets every change:
///
/// ```swift
/// final class QuizStore: DependencyKey {
///     let quizzes = Shared<[QuizItem]>([])
///
///     func save(_ quiz: QuizItem) async {
///         await api.save(quiz)
///         quizzes.update { $0.append(quiz) }   // every screen listening sees it
///     }
/// }
/// ```
///
/// A screen listens with a subscription:
///
/// ```swift
/// case .appeared:
///     return .listen(to: quizStore.quizzes.values(), onEach: Action.quizzesChanged)
///         .cancellable(id: "quizzes", cancelInFlight: true)
/// ```
public final class Shared<Value: Sendable>: Sendable {
    private struct Storage {
        var value: Value
        var listeners: [Int: AsyncStream<Value>.Continuation] = [:]
        var nextListenerID = 0
    }

    private let storage: OSAllocatedUnfairLock<Storage>

    public init(_ value: Value) {
        storage = OSAllocatedUnfairLock(initialState: Storage(value: value))
    }

    /// How many listeners are registered. Used by tests to check stopped listeners are removed.
    package var listenerCount: Int {
        storage.withLock { $0.listeners.count }
    }

    /// The value now.
    public var value: Value {
        storage.withLock { $0.value }
    }

    /// Changes the value, then tells every listener.
    ///
    /// Listeners are told while the lock is held, so they always see changes in the order they
    /// were made, even when several threads change the value at once.
    ///
    /// - Important: `change` must only change the value it is given. Reading or updating this
    ///   same `Shared` inside it crashes the app.
    public func update(_ change: (inout Value) -> Void) {
        // Unchecked because `change` is not `@Sendable`. Safe: it runs right here, on this thread,
        // before `withLockUnchecked` returns, and the lock is held the whole time.
        storage.withLockUnchecked { storage in
            change(&storage.value)
            for (id, listener) in storage.listeners {
                if case .terminated = listener.yield(storage.value) {
                    storage.listeners[id] = nil
                }
            }
        }
    }

    /// A stream for one listener: the value now, then every change.
    ///
    /// Each call makes a new stream, so every listener gets every change. A listener that falls
    /// behind skips straight to the newest value, which is all a screen needs to show. The stream
    /// ends when its listener stops listening, such as when the command looping over it is
    /// cancelled.
    public func values() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Value.self,
            bufferingPolicy: .bufferingNewest(1)   // a slow listener only needs the latest value
        )
        let id = storage.withLock { storage in
            defer { storage.nextListenerID += 1 }
            return storage.nextListenerID
        }
        // Set before the listener is registered: if the stream has already ended, this runs at
        // once, and it takes the lock itself, so it must not run while the lock is held.
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { _ = $0.listeners.removeValue(forKey: id) }
        }
        storage.withLock { storage in
            storage.listeners[id] = continuation
            continuation.yield(storage.value)
        }
        return stream
    }
}
