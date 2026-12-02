import Observation

/// Holds a screen's state and runs its updater. The view reads from it and triggers actions on it.
///
/// ```swift
/// struct CounterView: View {
///     @State var provider = ViewStateProvider(initialState: Counter.State(), updater: Counter())
///
///     var body: some View {
///         Text("\(provider.count)")                       // read state
///         Button("+") { provider.trigger(.incrementTapped) } // trigger an action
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

    /// Triggers an action: the updater runs it and updates `state`.
    public func trigger(_ action: U.Action) {
        updater.update(&state, with: action)
    }

    /// Lets views write `provider.count` instead of `provider.state.count`.
    public subscript<Value>(dynamicMember keyPath: KeyPath<U.State, Value>) -> Value {
        state[keyPath: keyPath]
    }
}
