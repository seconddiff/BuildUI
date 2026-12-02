import os

/// Events that happen, sent to everyone listening at the time.
///
/// Stores use it for things that happen, such as a failed sync, where `Shared` is for values that
/// are, such as a list of quizzes:
///
/// | | `Shared` | `Broadcast` |
/// |---|---|---|
/// | Holds | the value now | nothing |
/// | A new listener first gets | the value now | nothing: only events sent from then on |
/// | A listener that falls behind | skips to the newest value | gets every event, in order |
///
/// ```swift
/// enum SyncEvent: Sendable, Equatable {
///     case started
///     case finished
///     case failed(reason: String)
/// }
///
/// final class SyncStore: DependencyKey {
///     let events = Broadcast<SyncEvent>()
///
///     func sync() async {
///         events.send(.started)
///         …
///         events.send(.failed(reason: "No connection"))
///     }
/// }
/// ```
///
/// A screen listens with a subscription:
///
/// ```swift
/// case .appeared:
///     return .listen(to: syncStore.events.values(), onEach: Action.syncEventReceived)
///         .cancellable(id: "sync", cancelInFlight: true)
/// ```
public final class Broadcast<Event: Sendable>: Sendable {
    private struct Storage {
        var listeners: [Int: AsyncStream<Event>.Continuation] = [:]
        var nextListenerID = 0
    }

    private let storage = OSAllocatedUnfairLock(uncheckedState: Storage())

    public init() {}

    /// How many listeners are registered. Used by tests to check stopped listeners are removed.
    package var listenerCount: Int {
        storage.withLockUnchecked { $0.listeners.count }
    }

    /// Sends `event` to everyone listening now.
    ///
    /// Listeners are told while the lock is held, so they always get events in the order they
    /// were sent, even when several threads send at once.
    public func send(_ event: Event) {
        storage.withLockUnchecked { storage in
            for (id, listener) in storage.listeners {
                if case .terminated = listener.yield(event) {
                    storage.listeners[id] = nil
                }
            }
        }
    }

    /// A stream for one listener: every event sent from now on, in order.
    ///
    /// Each call makes a new stream, so every listener gets every event. The stream ends when its
    /// listener stops listening, such as when the command looping over it is cancelled.
    public func values() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)   // keeps every event
        let id = storage.withLockUnchecked { storage in
            defer { storage.nextListenerID += 1 }
            return storage.nextListenerID
        }
        // Set before the listener is registered: if the stream has already ended, this runs at
        // once, and it takes the lock itself, so it must not run while the lock is held.
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLockUnchecked { _ = $0.listeners.removeValue(forKey: id) }
        }
        storage.withLockUnchecked { $0.listeners[id] = continuation }
        return stream
    }
}
