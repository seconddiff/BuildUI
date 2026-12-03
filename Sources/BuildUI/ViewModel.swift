import Observation

/// Holds a screen's state and runs its updater. The view reads from it and triggers actions on it.
///
/// Views hold it in `@State`, so it survives SwiftUI rebuilding the view: with `let`, a pushed
/// screen gets a new, empty view model whenever the navigation stack changes.
///
/// ```swift
/// struct CounterView: View {
///     @State var model: ViewModelOf<Counter>
///
///     var body: some View {
///         Text("\(model.count)")                            // read state
///         Button("+") { model.trigger(.incrementTapped) }   // trigger an action
///     }
/// }
///
/// CounterView(model: ViewModel(of: Counter()))
/// ```
///
/// A screen that navigates gets a handler for its `NavigationAction`s, usually from a router:
///
/// ```swift
/// QuizView(model: ViewModel(of: Quiz()) { navigationAction in
///     switch navigationAction {
///     case .showResults(let quizID): router.push(.results(quizID: quizID))
///     case .previousScreen: router.back()
///     }
/// })
/// ```
@MainActor
@Observable
@dynamicMemberLookup
public final class ViewModel<U: Updater> {
    /// The current state. Views can read it, but only `trigger(_:)` can change it.
    public private(set) var state: U.State

    private let updater: U

    /// The dependencies `update` and every command run with. Taken when the view model is created.
    @ObservationIgnored private let dependencies: DependencyValues

    /// Handles the updater's `.navigate(to:)` commands. Usually set by a router.
    @ObservationIgnored package var onNavigation: ((U.NavigationAction) -> Void)?

    /// When set, actions triggered by commands go here instead of to the updater, with the run
    /// they came from and its command's ID. Used by `TestViewModel`, which checks each one before
    /// running it.
    @ObservationIgnored package var onCommandAction: (
        (U.Action, _ runID: Int, _ id: AnyHashable?) -> Void
    )?

    /// Called whenever `.cancel(id:)` or `cancelInFlight` cancels the runs with `id`, numbered up
    /// to `lastRunID`, whether they are still running or not. Used by `TestViewModel`.
    @ObservationIgnored package var onCancel: ((_ id: AnyHashable, _ lastRunID: Int) -> Void)?

    /// The commands that are running, by a number unique to each run.
    @ObservationIgnored private var runningCommands: [Int: RunningCommand] = [:]
    @ObservationIgnored private var nextRunID = 0

    /// A command's run. It stays here until its task ends, even once cancelled, so `finish()`
    /// in tests waits for cancelled work that is still winding down.
    private struct RunningCommand {
        let task: Task<Void, Never>
        let id: AnyHashable?
        let keepsRunningAfterClose: Bool
        var isCancelled = false
    }

    /// Creates a view model that runs `updater`, starting from `initialState`.
    ///
    /// ```swift
    /// ViewModel(of: Counter(), initialState: .init(count: 99))
    /// ```
    ///
    /// When `State` is `DefaultInitializable`, `initialState` can be left out.
    ///
    /// - Parameters:
    ///   - onNavigation: Called with every `NavigationAction` the updater asks for. Leave it out
    ///     for screens that do not navigate, and in previews; navigation is then ignored.
    ///   - withDependencies: Replaces dependencies for this view model only, such as in a preview:
    ///     `withDependencies: { $0[QuizClient.self] = QuizClient(save: { _ in 7 }) }`. Leave it out to use live values.
    public convenience init(
        of updater: U,
        initialState: U.State,
        onNavigation: ((U.NavigationAction) -> Void)? = nil,
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        var dependencies = DependencyValues.current
        changeDependencies(&dependencies)
        self.init(of: updater, initialState: initialState, dependencies: dependencies, onNavigation: onNavigation)
    }

    /// Creates a view model with exactly these dependencies. Used by `TestViewModel`.
    package init(
        of updater: U,
        initialState: U.State,
        dependencies: DependencyValues,
        onNavigation: ((U.NavigationAction) -> Void)? = nil
    ) {
        self.updater = updater
        self.state = initialState
        self.dependencies = dependencies
        self.onNavigation = onNavigation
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
    /// is marked `keepsRunningAfterClose()`. A command marked so still makes the caller wait until
    /// it finishes, even once the caller is cancelled.
    ///
    /// ```swift
    /// .refreshable { await model.triggerAndWait(.refresh) }
    /// ```
    public func triggerAndWait(_ action: U.Action) async {
        // Captured as plain values, so the cancellation handler can run on any thread.
        let started = start(action).map { (task: $0.task, cancelsWithCaller: !$0.keepsRunningAfterClose) }
        await withTaskCancellationHandler {
            for command in started {
                await command.task.value
            }
        } onCancel: {
            for command in started where command.cancelsWithCaller {
                command.task.cancel()
            }
        }
    }

    /// Lets views write `model.count` instead of `model.state.count`.
    public subscript<Value>(dynamicMember keyPath: KeyPath<U.State, Value>) -> Value {
        state[keyPath: keyPath]
    }

    /// Runs the updater, then the command it returned. Returns the commands that started running.
    @discardableResult
    private func start(_ action: U.Action) -> [RunningCommand] {
        let command = DependencyValues.$current.withValue(dependencies) {
            updater.update(&state, with: action)
        }
        return perform(command)
    }

    private func perform(_ command: Command<U>) -> [RunningCommand] {
        switch command.work {
        case .none:
            return []

        case .cancel(let id):
            cancelCommands(withID: id)
            return []

        case .navigate(let navigationAction):
            onNavigation?(navigationAction)
            return []

        case .merge(let commands):
            if let id = command.id, command.cancelInFlight {
                cancelCommands(withID: id)
            }
            return commands.flatMap { part in
                var part = part
                part.id = part.id ?? command.id
                part.survivesClose = part.survivesClose || command.survivesClose
                return perform(part)
            }

        case .run(let operation):
            if let id = command.id, command.cancelInFlight {
                cancelCommands(withID: id)
            }
            nextRunID += 1
            let runID = nextRunID
            // Weak, so a long-running command does not keep a closed screen's view model alive.
            let id = command.id
            let trigger = Trigger<U.Action> { [weak self] action in
                guard let self else { return }
                if let onCommandAction {
                    onCommandAction(action, runID, id)
                } else {
                    self.trigger(action)
                }
            }
            // Runs on the main actor, so it cannot start before it is stored below.
            let dependencies = dependencies
            let task = Task { [weak self] in
                await DependencyValues.$current.withValue(dependencies) {
                    await operation(trigger)
                }
                self?.runningCommands[runID] = nil
            }
            let running = RunningCommand(
                task: task,
                id: command.id,
                keepsRunningAfterClose: command.survivesClose
            )
            runningCommands[runID] = running
            return [running]
        }
    }

    private func cancelCommands(withID id: AnyHashable) {
        for (runID, command) in runningCommands where command.id == id && !command.isCancelled {
            cancel(runID)
        }
        onCancel?(id, nextRunID)
    }

    private func cancel(_ runID: Int) {
        runningCommands[runID]?.task.cancel()
        runningCommands[runID]?.isCancelled = true
    }

    /// How many commands are still running, cancelled ones that have not ended yet included. Used
    /// by `TestViewModel`.
    package var runningCommandCount: Int {
        runningCommands.count
    }

    /// Does what closing the screen does: cancels running commands, except those marked
    /// `keepsRunningAfterClose()`. Used by `TestViewModel.close()`.
    package func cancelCommandsForClose() {
        for (runID, command) in runningCommands where !command.keepsRunningAfterClose {
            cancel(runID)
        }
    }

    /// Cancels every running command. Used by `TestViewModel`.
    package func cancelAllCommands() {
        for command in runningCommands.values {
            command.task.cancel()
        }
        runningCommands.removeAll()
    }
}

extension ViewModel where U.State: DefaultInitializable {
    /// Creates a view model that runs `updater`, starting from an empty `State()`.
    ///
    /// ```swift
    /// ViewModel(of: Counter())
    /// ViewModel(of: NumberLoader(fetchNumber: api.fetchNumber))
    /// ViewModel(of: Quiz()) { navigationAction in … }
    /// ```
    public convenience init(
        of updater: U,
        onNavigation: ((U.NavigationAction) -> Void)? = nil,
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        self.init(
            of: updater,
            initialState: U.State(),
            onNavigation: onNavigation,
            withDependencies: changeDependencies
        )
    }
}

/// The type to write for a screen's view model. It reads as "the view state view model of `Counter`":
///
/// ```swift
/// @State var model: ViewModelOf<Counter>
/// ```
public typealias ViewModelOf<U: Updater> = ViewModel<U>
