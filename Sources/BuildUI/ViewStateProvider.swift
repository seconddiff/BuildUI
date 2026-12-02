import Observation

/// Holds a screen's state and runs its updater. The view reads from it and triggers actions on it.
///
/// ```swift
/// struct CounterView: View {
///     @State var provider: ViewStateProviderOf<Counter>
///
///     var body: some View {
///         Text("\(provider.count)")                            // read state
///         Button("+") { provider.trigger(.incrementTapped) }   // trigger an action
///     }
/// }
///
/// CounterView(provider: ViewStateProvider(of: Counter()))
/// ```
@MainActor
@Observable
@dynamicMemberLookup
public final class ViewStateProvider<U: Updater> {
    /// The current state. Views can read it, but only `trigger(_:)` can change it.
    public private(set) var state: U.State

    private let updater: U

    /// Creates a provider that runs `updater`, starting from `initialState`.
    ///
    /// ```swift
    /// ViewStateProvider(of: Counter(), initialState: .init(count: 99))
    /// ```
    ///
    /// When `State` is `DefaultInitializable`, `initialState` can be left out.
    public init(of updater: U, initialState: U.State) {
        self.updater = updater
        self.state = initialState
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

extension ViewStateProvider where U.State: DefaultInitializable {
    /// Creates a provider that runs `updater`, starting from an empty `State()`.
    ///
    /// ```swift
    /// ViewStateProvider(of: Counter())
    /// ViewStateProvider(of: NumberLoader(fetchNumber: api.fetchNumber))
    /// ```
    public convenience init(of updater: U) {
        self.init(of: updater, initialState: U.State())
    }
}

/// The type to write for a screen's provider. It reads as "the view state provider of `Counter`":
///
/// ```swift
/// @State var provider: ViewStateProviderOf<Counter>
/// ```
public typealias ViewStateProviderOf<U: Updater> = ViewStateProvider<U>
