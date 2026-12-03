import BuildUI
import BuildUITesting
import Testing

/// Stops its own command when the first value arrives, like a timer that stops at zero.
private struct StopsAtFirst: Updater {
    struct State: DefaultStateEquatable {
        var seen: [Int] = []
    }

    enum Action: Equatable {
        case started
        case stopTapped
        case got(Int)
    }

    enum NavigationAction: Equatable {}

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .started:
            // On the main actor, so both are sent before the test can receive the first.
            return .run { @MainActor trigger in
                trigger(.got(1))
                trigger(.got(2))
            }
            .cancellable(id: "values")
        case .stopTapped:
            return .cancel(id: "values")
        case .got(let value):
            state.seen.append(value)
            return value == 1 ? .cancel(id: "values") : .none
        }
    }
}

/// Runs work that ignores cancellation until `gate` opens.
private struct SlowToStop: Updater {
    struct State: DefaultStateEquatable {}

    enum Action: Equatable {
        case started
        case stopTapped
    }

    enum NavigationAction: Equatable {}

    let gate: Gate

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .started:
            return .run { [gate] _ in await gate.wait() }.cancellable(id: "work")
        case .stopTapped:
            return .cancel(id: "work")
        }
    }
}

@MainActor
struct TestViewModelCancellationTests {
    @Test func anActionThatStopsItsCommandDropsWhatTheCommandSentAfterIt() async {
        let model = TestViewModel(of: StopsAtFirst())

        await model.trigger(.started)
        await model.receive(.got(1)) { $0.seen = [1] }

        await model.finish()   // .got(2) would never have reached the app's screen
    }

    @Test func theAppDropsWhatAStoppedCommandSendsAfterwards() async {
        let model = ViewModel(of: StopsAtFirst())

        await model.triggerAndWait(.started)

        #expect(model.seen == [1])
    }

    @Test func actionsQueuedBeforeATappedCancelStillArrive() async {
        let model = TestViewModel(of: StopsAtFirst())

        await model.trigger(.started)
        await model.trigger(.stopTapped)   // in the app, .got(1) ran before this tap

        await model.receive(.got(1)) { $0.seen = [1] }
        await model.finish()
    }

    @Test func finishWaitsForCancelledWorkThatHasNotStoppedYet() async {
        let gate = Gate()
        let model = TestViewModel(of: SlowToStop(gate: gate))

        await model.trigger(.started)
        await model.trigger(.stopTapped)

        await withKnownIssue {
            await model.finish(timeout: .milliseconds(10))   // the cancelled work is still running
        }
        await gate.open()
    }
}
