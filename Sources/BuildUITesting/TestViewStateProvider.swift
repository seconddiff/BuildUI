import BuildUI
import Testing

/// Tests an updater step by step, and fails the test if anything happens that the test did not
/// expect.
///
/// ```swift
/// @MainActor @Test func loadsANumber() async {
///     let provider = TestViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
///
///     await provider.trigger(.loadTapped) {
///         $0.isLoading = true
///     }
///     await provider.receive(.numberLoaded(42)) {
///         $0.isLoading = false
///         $0.number = 42
///     }
///     await provider.finish()
/// }
/// ```
///
/// Each step describes how the state should change, by changing a copy of the state before the
/// step. The step fails if the real state ends up different, so a change the test did not
/// describe is caught too.
///
/// - `trigger(_:_:)` runs an action, like a tap in the view.
/// - `receive(_:_:)` waits for the next action a command triggered, checks it is the one
///   expected, then runs it. Actions from commands only run when received, so every step is
///   in the test, in order.
/// - `receiveNavigation(to:)` checks the next navigation the updater asked for.
/// - `finish()` waits for running commands, then fails if any action or navigation was not
///   received.
@MainActor
public final class TestViewStateProvider<U: Updater> where U.State: Equatable {
    private let provider: ViewStateProvider<U>
    private var receivedActions: [U.Action] = []
    private var navigationActions: [U.NavigationAction] = []
    private var isClosed = false

    /// The current state.
    public var state: U.State {
        provider.state
    }

    /// Creates a test provider.
    ///
    /// - Parameter withDependencies: Replaces the dependencies the updater uses. Every dependency
    ///   used without being replaced here fails the test, so a test never quietly reaches a live
    ///   service:
    ///
    ///   ```swift
    ///   TestViewStateProvider(of: Quiz()) {
    ///       $0[QuizClient.self] = QuizClient(save: { _ in 7 })
    ///   }
    ///   ```
    public init(
        of updater: U,
        initialState: U.State,
        sourceLocation: SourceLocation = #_sourceLocation,
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        let updaterName = String(describing: U.self)
        // Points at the line that created this test provider, where the replacement belongs.
        var dependencies = DependencyValues.testing { dependency in
            Issue.record(
                """
                \(updaterName) used \(dependency), which the test did not replace. Replace it:
                  TestViewStateProvider(of: …) { $0[\(dependency).self] = … }
                """,
                sourceLocation: sourceLocation
            )
        }
        changeDependencies(&dependencies)
        provider = ViewStateProvider(of: updater, initialState: initialState, dependencies: dependencies)
        provider.onCommandAction = { [weak self] action in
            guard let self, !self.isClosed else { return }   // a closed screen hears nothing
            self.receivedActions.append(action)
        }
        provider.onNavigation = { [weak self] navigationAction in
            guard let self, !self.isClosed else { return }
            self.navigationActions.append(navigationAction)
        }
    }

    /// Triggers `action`, as the view would, and checks the state changed as `expectedChange`
    /// describes. Leave `expectedChange` out when the state should not change.
    public func trigger(
        _ action: U.Action,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ expectedChange: ((inout U.State) -> Void)? = nil
    ) async {
        if !receivedActions.isEmpty {
            Issue.record(
                "Commands triggered actions that were not received before triggering \(action): \(receivedActions)",
                sourceLocation: sourceLocation
            )
        }
        run(action, expectedChange, sourceLocation)
        // Lets commands that finish straight away run before the next step.
        await Task.yield()
    }

    /// Waits for the next action a command triggered, checks it is `expectedAction`, runs it,
    /// and checks the state changed as `expectedChange` describes.
    public func receive(
        _ expectedAction: U.Action,
        timeout: Duration = .seconds(1),
        sourceLocation: SourceLocation = #_sourceLocation,
        _ expectedChange: ((inout U.State) -> Void)? = nil
    ) async where U.Action: Equatable {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while receivedActions.isEmpty, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        guard !receivedActions.isEmpty else {
            Issue.record(
                "Expected to receive \(expectedAction), but no action arrived within \(timeout).",
                sourceLocation: sourceLocation
            )
            return
        }
        let action = receivedActions.removeFirst()
        guard action == expectedAction else {
            Issue.record(
                "Expected to receive \(expectedAction), but received \(action).",
                sourceLocation: sourceLocation
            )
            return
        }
        run(action, expectedChange, sourceLocation)
        await Task.yield()
    }

    /// Checks that the next navigation the updater asked for is `expectedNavigationAction`.
    public func receiveNavigation(
        to expectedNavigationAction: U.NavigationAction,
        sourceLocation: SourceLocation = #_sourceLocation
    ) where U.NavigationAction: Equatable {
        guard !navigationActions.isEmpty else {
            Issue.record(
                "Expected navigation to \(expectedNavigationAction), but the updater did not navigate.",
                sourceLocation: sourceLocation
            )
            return
        }
        let navigationAction = navigationActions.removeFirst()
        if navigationAction != expectedNavigationAction {
            Issue.record(
                "Expected navigation to \(expectedNavigationAction), but it navigated to \(navigationAction).",
                sourceLocation: sourceLocation
            )
        }
    }

    /// Closes the screen, as the user leaving it would.
    ///
    /// Running commands are cancelled, except those marked `keepsRunningAfterClose()`, which go
    /// on to the end. Actions and navigation that commands trigger from now on are ignored, as
    /// there is no screen left to update. Use it to end subscriptions before `finish()`:
    ///
    /// ```swift
    /// await provider.trigger(.appeared)                  // starts listening to a store
    /// await provider.receive(.quizzesChanged([]))
    /// provider.close()                                   // the user leaves; the subscription stops
    /// await provider.finish()
    /// ```
    ///
    /// Actions and navigation received before closing must still be received.
    public func close() {
        isClosed = true
        provider.cancelCommandsForClose()
    }

    /// Waits for running commands to finish, then checks that every action and navigation they
    /// caused was received. Call it at the end of every test.
    ///
    /// Commands still running after `timeout`, such as a subscription, fail the test and are
    /// cancelled. Stop those first, with the action that cancels them or with `close()`.
    public func finish(
        timeout: Duration = .seconds(1),
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while provider.runningCommandCount > 0, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        if provider.runningCommandCount > 0 {
            Issue.record(
                "\(provider.runningCommandCount) command(s) still running after \(timeout).",
                sourceLocation: sourceLocation
            )
            provider.cancelAllCommands()
        }
        if !receivedActions.isEmpty {
            Issue.record(
                "Commands triggered actions that were never received: \(receivedActions)",
                sourceLocation: sourceLocation
            )
        }
        if !navigationActions.isEmpty {
            Issue.record(
                "The updater navigated, but the test never received it: \(navigationActions)",
                sourceLocation: sourceLocation
            )
        }
    }

    private func run(
        _ action: U.Action,
        _ expectedChange: ((inout U.State) -> Void)?,
        _ sourceLocation: SourceLocation
    ) {
        var expected = provider.state
        expectedChange?(&expected)
        provider.trigger(action)
        let actual = provider.state
        if actual != expected {
            Issue.record(
                """
                State after \(action) is not what the test expected.
                  Expected: \(expected)
                    Actual: \(actual)
                """,
                sourceLocation: sourceLocation
            )
        }
    }
}

extension TestViewStateProvider where U.State: DefaultInitializable {
    /// Creates a test provider that starts from an empty `State()`.
    public convenience init(
        of updater: U,
        sourceLocation: SourceLocation = #_sourceLocation,
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        self.init(
            of: updater,
            initialState: U.State(),
            sourceLocation: sourceLocation,
            withDependencies: changeDependencies
        )
    }
}
