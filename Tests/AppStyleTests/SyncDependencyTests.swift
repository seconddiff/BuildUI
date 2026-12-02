import Testing
import BuildUI
import BuildUITesting

/// A client with a synchronous call and a stream: neither needs `await` to start.
struct Tracker: DependencyKey {
    var track: @Sendable (String) -> Void
    var numbers: @Sendable () -> AsyncStream<Int>

    static let liveValue = Tracker(track: { _ in }, numbers: { AsyncStream { $0.finish() } })
    static let testValue = Tracker(track: { _ in }, numbers: { AsyncStream { $0.finish() } })
}

/// Uses a dependency inside `.run` without `await`, the way most clients are called.
struct Tracked: Updater {
    struct State: DefaultStateEquatable {
        var total = 0
    }

    enum Action: Equatable {
        case saveTapped
        case numberArrived(Int)
    }

    @Dependency(Tracker.self) var tracker

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            return .run { [tracker] trigger in   // capture dependencies used without await
                tracker.track("saved")
                for await number in tracker.numbers() {
                    await trigger(.numberArrived(number))
                }
            }
        case .numberArrived(let number):
            state.total += number
            return .none
        }
    }
}

@MainActor
struct SyncDependencyTests {
    @Test func aDependencyIsUsedInsideRunWithoutAwait() async {
        let (events, tracked) = AsyncStream<String>.makeStream()
        let provider = TestViewStateProvider(of: Tracked()) {
            $0[Tracker.self] = Tracker(
                track: { tracked.yield($0) },
                numbers: { AsyncStream { $0.yield(2); $0.yield(3); $0.finish() } }
            )
        }
        await provider.trigger(.saveTapped)
        await provider.receive(.numberArrived(2)) { $0.total = 2 }
        await provider.receive(.numberArrived(3)) { $0.total = 5 }
        await provider.finish()

        var iterator = events.makeAsyncIterator()
        #expect(await iterator.next() == "saved")
    }
}
