import Observation

/// Holds a screen's state and runs its updater. The view reads from it and triggers actions on it.
///
/// ```swift
/// struct CounterView: View {
///     @State var provider = ViewStateProvider(initialState: Counter.State(), updater: Counter())
///
///     var body: some View {
///         Text("\(provider.count)")                            // read state
///         Button("+") { provider.trigger(.incrementTapped) }   // trigger an action
///     }
/// }
/// ```
@MainActor
@Observable
@dynamicMemberLookup
public final class ViewStateProvider<U: Updater> {
    /// The current state. Views can read it, but only `trigger(_:)` can change it.
    public private(set) var state: U.State

    private let updater: U

    public init(initialState: U.State, updater: U) {
        self.state = initialState
        self.updater = updater
    }

    /// Triggers an action: the updater updates `state`, and any command it returns starts running.
    ///
    /// Returns straight away, so it fits synchronous places such as button handlers.
    public func trigger(_ action: U.Action) {
        start(action)
    }

    /// Triggers an action and waits until the command it returned has finished.
    ///
    /// Use it from async code: `.task`, `.refreshable` and tests. If the caller is cancelled
    /// (the view disappears, the user cancels a refresh), the command is cancelled too.
    ///
    /// ```swift
    /// .refreshable { await provider.triggerAndWait(.refresh) }
    /// ```
    public func triggerAndWait(_ action: U.Action) async {
        guard let task = start(action) else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Lets views write `provider.count` instead of `provider.state.count`.
    public subscript<Value>(dynamicMember keyPath: KeyPath<U.State, Value>) -> Value {
        state[keyPath: keyPath]
    }

    /// Runs the updater, then the command it returned, if any.
    @discardableResult
    private func start(_ action: U.Action) -> Task<Void, Never>? {
        let command = updater.update(&state, with: action)
        guard let operation = command.operation else { return nil }
        // Weak, so a long-running command does not keep a closed screen's provider alive.
        let trigger = Trigger<U.Action> { [weak self] action in
            self?.trigger(action)
        }
        return Task {
            await operation(trigger)
        }
    }
}
