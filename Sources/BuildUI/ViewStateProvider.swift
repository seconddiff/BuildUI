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

    /// The commands that are running, by a number unique to each run.
    @ObservationIgnored private var runningCommands: [Int: RunningCommand] = [:]
    @ObservationIgnored private var nextRunID = 0

    private struct RunningCommand {
        let task: Task<Void, Never>
        let id: AnyHashable?
        let keepsRunningAfterClose: Bool
    }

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

    /// The screen has closed: stop its work, except commands marked `keepsRunningAfterClose()`.
    isolated deinit {
        for command in runningCommands.values where !command.keepsRunningAfterClose {
            command.task.cancel()
        }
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
    /// (the view disappears, the user cancels a refresh), the command is cancelled too, unless it
    /// is marked `keepsRunningAfterClose()`.
    ///
    /// ```swift
    /// .refreshable { await provider.triggerAndWait(.refresh) }
    /// ```
    public func triggerAndWait(_ action: U.Action) async {
        guard let command = start(action) else { return }
        let task = command.task
        let cancelsWithCaller = !command.keepsRunningAfterClose
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            if cancelsWithCaller { task.cancel() }
        }
    }

    /// Lets views write `provider.count` instead of `provider.state.count`.
    public subscript<Value>(dynamicMember keyPath: KeyPath<U.State, Value>) -> Value {
        state[keyPath: keyPath]
    }

    /// Runs the updater, then the command it returned, if any.
    @discardableResult
    private func start(_ action: U.Action) -> RunningCommand? {
        let command = updater.update(&state, with: action)

        switch command.work {
        case .none:
            return nil

        case .cancel(let id):
            cancelCommands(withID: id)
            return nil

        case .run(let operation):
            if let id = command.id, command.cancelInFlight {
                cancelCommands(withID: id)
            }
            nextRunID += 1
            let runID = nextRunID
            // Weak, so a long-running command does not keep a closed screen's provider alive.
            let trigger = Trigger<U.Action> { [weak self] action in
                self?.trigger(action)
            }
            // Runs on the main actor, so it cannot start before it is stored below.
            let task = Task { [weak self] in
                await operation(trigger)
                self?.runningCommands[runID] = nil
            }
            let running = RunningCommand(
                task: task,
                id: command.id,
                keepsRunningAfterClose: command.survivesClose
            )
            runningCommands[runID] = running
            return running
        }
    }

    private func cancelCommands(withID id: AnyHashable) {
        for (runID, command) in runningCommands where command.id == id {
            command.task.cancel()
            runningCommands[runID] = nil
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
