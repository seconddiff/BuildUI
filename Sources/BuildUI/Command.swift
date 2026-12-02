/// Async work an updater asks for, such as loading from an API.
///
/// `update(_:with:)` must stay quick and synchronous, so it cannot `await` anything. Instead it
/// returns a `Command` describing the work, and the view model runs it. When the work has a result,
/// the command triggers another action with it, and `update(_:with:)` puts it into state:
///
/// ```swift
/// case .loadTapped:
///     state.isLoading = true
///     return .run { [api] trigger in   // capture the dependencies the command uses
///         let number = await api.fetchNumber()
///         await trigger(.numberLoaded(number))
///     }
///
/// case .numberLoaded(let number):
///     state.isLoading = false
///     state.number = number
///     return .none
/// ```
///
/// ## Cancelling
///
/// Give a command an ID with `cancellable(id:cancelInFlight:)`, and stop it later with
/// `.cancel(id:)`:
///
/// ```swift
/// case .startTimerTapped:
///     return .run { trigger in … }.cancellable(id: "timer")
/// case .stopTimerTapped:
///     return .cancel(id: "timer")
/// ```
///
/// Commands are also cancelled when the screen closes (its view model is freed). Mark work that must
/// finish anyway, such as saving or uploading, with `keepsRunningAfterClose()`.
///
/// ## Navigating
///
/// Ask to go somewhere else with `.navigate(to:)`. Whoever created the view model, usually a router,
/// decides what that means:
///
/// ```swift
/// case .saved(let quizID):
///     return .navigate(to: .showResults(quizID: quizID))
/// ```
///
/// A command is typed by its updater, `Command<Self>`, so it can carry both the updater's
/// `Action`s and its `NavigationAction`s.
public struct Command<U: Updater> {
    enum Work {
        case none
        case run(@Sendable (Trigger<U.Action>) async -> Void)
        case cancel(id: AnyHashable)
        case navigate(U.NavigationAction)
        case merge([Command])
    }

    let work: Work
    var id: AnyHashable?
    var cancelInFlight = false
    var survivesClose = false

    /// No work to do.
    public static var none: Self {
        Self(work: .none)
    }

    /// Runs `operation` in the background. Use the `trigger` it receives to send results back.
    public static func run(_ operation: @escaping @Sendable (Trigger<U.Action>) async -> Void) -> Self {
        Self(work: .run(operation))
    }

    /// Does several commands, in order: for when one action needs more than one thing done.
    ///
    /// ```swift
    /// case .lastAnswerTapped:
    ///     return .merge(
    ///         .cancel(id: "timer"),
    ///         .navigate(to: .results(score: state.score))
    ///     )
    /// ```
    ///
    /// Commands that run do so at the same time, so their actions can arrive in any order.
    /// `cancellable(id:cancelInFlight:)` and `keepsRunningAfterClose()` on a merged command apply
    /// to each command in it that does not set its own.
    public static func merge(_ commands: Self...) -> Self {
        Self(work: .merge(commands))
    }

    /// Triggers an action for every element of `stream`, such as a store's `Shared` values or
    /// `Broadcast` events, for as long as the command runs.
    ///
    /// ```swift
    /// case .appeared:
    ///     return .listen(to: syncStore.events.values(), onEach: Action.syncEventReceived)
    ///         .cancellable(id: "sync", cancelInFlight: true)
    /// ```
    ///
    /// `stream` is created right here, while `update(_:with:)` runs, so the listener is in place
    /// before `trigger(_:)` returns: nothing sent after the action can be missed. Calling
    /// `values()` inside `.run` instead starts listening a moment later, on another task, and an
    /// event sent in between is lost.
    public static func listen<Element: Sendable>(
        to stream: AsyncStream<Element>,
        onEach action: @escaping @Sendable (Element) -> U.Action
    ) -> Self {
        .run { trigger in
            for await element in stream {
                await trigger(action(element))
            }
        }
    }

    /// Cancels every running command that was given `id`.
    public static func cancel(id: some Hashable) -> Self {
        Self(work: .cancel(id: AnyHashable(id)))
    }

    /// Asks to navigate. The view model passes `navigationAction` to its `onNavigation` handler
    /// straight away; the updater never knows which screen comes next or how it is shown.
    public static func navigate(to navigationAction: U.NavigationAction) -> Self {
        Self(work: .navigate(navigationAction))
    }

    /// Gives this command an ID, so it can be cancelled with `.cancel(id:)`.
    ///
    /// - Parameter cancelInFlight: When `true`, starting this command first cancels any command
    ///   already running with the same ID, so only the newest one runs. Use it where only the
    ///   latest result matters, such as search-as-you-type or refresh.
    ///
    /// ```swift
    /// case .queryChanged(let query):
    ///     state.query = query
    ///     return .run { [api] trigger in
    ///         try? await Task.sleep(for: .milliseconds(300))   // debounce; a newer search cancels it
    ///         await trigger(.resultsLoaded(await api.search(query)))
    ///     }
    ///     .cancellable(id: "search", cancelInFlight: true)
    /// ```
    public func cancellable(id: some Hashable, cancelInFlight: Bool = false) -> Self {
        var copy = self
        copy.id = AnyHashable(id)
        copy.cancelInFlight = cancelInFlight
        return copy
    }

    /// Lets this command finish even if the screen closes first. Use it for work that must not be
    /// lost halfway, such as saving or uploading.
    ///
    /// ```swift
    /// case .saveTapped:
    ///     state.isSaving = true
    ///     return .run { [api] trigger in
    ///         await api.save(draft)
    ///         await trigger(.saved)
    ///     }
    ///     .keepsRunningAfterClose()
    /// ```
    ///
    /// - Closing the screen does not cancel it, and neither does cancelling a `triggerAndWait`
    ///   caller, such as a `.task` whose view disappears.
    /// - `.cancel(id:)` and `cancelInFlight` still cancel it, because the updater asked for that.
    /// - Actions it triggers after the screen has closed are dropped: there is no screen left to
    ///   update. The work itself still runs to the end.
    public func keepsRunningAfterClose() -> Self {
        var copy = self
        copy.survivesClose = true
        return copy
    }
}

/// Handed to a command so it can trigger actions back on the view model.
///
/// Call it like a function: `await trigger(.numberLoaded(42))`. It hops to the main actor, where
/// the view model runs `update(_:with:)`.
///
/// Once its command has been cancelled, it does nothing, so a cancelled command can never write
/// an old result over newer state. Call it from the command's own task: inside a separate
/// `Task { }` or a callback it cannot tell that the command was cancelled.
@MainActor
public struct Trigger<Action>: Sendable {
    let trigger: @MainActor @Sendable (Action) -> Void

    /// Sends `action` to the screen, as `await trigger(.loaded(items))`. Does nothing once the
    /// command has been cancelled, so a stopped command never changes the screen.
    public func callAsFunction(_ action: Action) {
        guard !Task.isCancelled else { return }
        trigger(action)
    }
}
