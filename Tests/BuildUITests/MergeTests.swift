import BuildUI
import BuildUITesting
import Testing

/// Loads two things at once, and can stop a timer and leave in one action.
struct Dashboard: Updater {
    struct State: DefaultStateEquatable {
        var loaded: Set<String> = []
        var ticks = 0
    }

    enum Action: Equatable {
        case appeared
        case loaded(String)
        case startTimer
        case tick
        case doneTapped
    }

    enum NavigationAction: Equatable {
        case previousScreen
    }

    let ticks: @Sendable () -> AsyncStream<Void>

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .merge(
                .run { trigger in await trigger(.loaded("news")) },
                .run { trigger in await trigger(.loaded("weather")) }
            )
        case .loaded(let name):
            state.loaded.insert(name)
            return .none
        case .startTimer:
            return .listen(to: ticks(), onEach: { _ in .tick })
                .cancellable(id: "timer", cancelInFlight: true)
        case .tick:
            state.ticks += 1
            return .none
        case .doneTapped:
            return .merge(
                .cancel(id: "timer"),
                .navigate(to: .previousScreen)
            )
        }
    }
}

@MainActor
struct MergeTests {
    @Test func everyMergedCommandRuns() async {
        let model = ViewModel(of: Dashboard(ticks: { AsyncStream { _ in } }))
        await model.triggerAndWait(.appeared)   // waits for both
        #expect(model.loaded == ["news", "weather"])
    }

    @Test func oneActionStopsTheTimerAndLeaves() async {
        let (ticks, tick) = AsyncStream<Void>.makeStream()
        let model = TestViewModel(of: Dashboard(ticks: { ticks }))

        await model.trigger(.startTimer)
        tick.yield()
        await model.receive(.tick) { $0.ticks = 1 }

        await model.trigger(.doneTapped)
        model.receiveNavigation(to: .previousScreen)
        tick.yield()          // the timer is stopped: nothing arrives
        await model.finish()
    }

    @Test func anIDOnAMergeAppliesToEachCommandInIt() async {
        let (stopped, reportStopped) = AsyncStream<Void>.makeStream()
        struct Loader: Updater {
            struct State: DefaultStateEquatable {}
            enum Action: Equatable { case load, stop }
            let reportStopped: @Sendable () -> Void

            func update(_ state: inout State, with action: Action) -> Command<Self> {
                switch action {
                case .load:
                    let wait: @Sendable (Trigger<Action>) async -> Void = { [reportStopped] _ in
                        try? await Task.sleep(for: .seconds(10))
                        reportStopped()
                    }
                    return .merge(.run(wait), .run(wait)).cancellable(id: "loads")
                case .stop:
                    return .cancel(id: "loads")
                }
            }
        }
        let model = ViewModel(of: Loader(reportStopped: { reportStopped.yield() }))

        model.trigger(.load)
        model.trigger(.stop)

        var iterator = stopped.makeAsyncIterator()
        await iterator.next()
        await iterator.next()   // both were cancelled
    }
}
