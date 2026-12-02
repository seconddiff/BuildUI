import Testing
import BuildUI
import BuildUITesting

// MARK: - A store with events

enum SyncEvent: Sendable, Equatable {
    case started
    case finished
    case failed(reason: String)
}

/// Syncs in the background and tells every screen what happened.
final class SyncStore: DependencyKey {
    let events = Broadcast<SyncEvent>()
    private let upload: @Sendable () async -> Bool

    init(upload: @escaping @Sendable () async -> Bool) {
        self.upload = upload
    }

    func sync() async {
        events.send(.started)
        if await upload() {
            events.send(.finished)
        } else {
            events.send(.failed(reason: "No connection"))
        }
    }

    static let liveValue = SyncStore(upload: { true })
    static let testValue = SyncStore(upload: { true })
}

/// Shows a banner while syncing, and an error if it fails.
struct SyncBanner: Updater {
    struct State: DefaultStateEquatable {
        var isSyncing = false
        var errorMessage: String?
    }

    enum Action: Equatable {
        case appeared
        case syncEventReceived(SyncEvent)
    }

    @Dependency(SyncStore.self) var syncStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .listen(to: syncStore.events.values(), onEach: Action.syncEventReceived)
                .cancellable(id: "sync", cancelInFlight: true)
        case .syncEventReceived(.started):
            state.isSyncing = true
            state.errorMessage = nil
            return .none
        case .syncEventReceived(.finished):
            state.isSyncing = false
            return .none
        case .syncEventReceived(.failed(let reason)):
            state.isSyncing = false
            state.errorMessage = reason
            return .none
        }
    }
}

// MARK: - Tests

@MainActor
struct BroadcastTests {
    @Test func everyListenerGetsEveryEvent() async {
        let events = Broadcast<Int>()
        var first = events.values().makeAsyncIterator()
        var second = events.values().makeAsyncIterator()

        events.send(1)
        events.send(2)

        #expect(await first.next() == 1)
        #expect(await first.next() == 2)
        #expect(await second.next() == 1)
        #expect(await second.next() == 2)
    }

    @Test func aNewListenerDoesNotGetEarlierEvents() async {
        let events = Broadcast<String>()
        events.send("before")   // nobody is listening: gone

        var listener = events.values().makeAsyncIterator()
        events.send("after")

        #expect(await listener.next() == "after")
    }

    @Test func aSlowListenerMissesNothing() async {
        let events = Broadcast<Int>()
        var listener = events.values().makeAsyncIterator()
        for number in 1...100 {
            events.send(number)
        }
        for number in 1...100 {
            #expect(await listener.next() == number)
        }
    }

    @Test func aScreenReactsToStoreEvents() async {
        let store = SyncStore(upload: { false })
        let banner = TestViewStateProvider(of: SyncBanner()) { $0[SyncStore.self] = store }

        await banner.trigger(.appeared)
        await store.sync()

        await banner.receive(.syncEventReceived(.started)) {
            $0.isSyncing = true
        }
        await banner.receive(.syncEventReceived(.failed(reason: "No connection"))) {
            $0.isSyncing = false
            $0.errorMessage = "No connection"
        }

        banner.close()
        await banner.finish()
    }

    @Test func listenIsInPlaceBeforeTriggerReturns() async {
        let store = SyncStore(upload: { true })
        let banner = ViewStateProvider(of: SyncBanner(), withDependencies: { $0[SyncStore.self] = store })

        banner.trigger(.appeared)
        store.events.send(.started)   // no waiting in between: must not be lost

        for _ in 0..<100 where !banner.isSyncing {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(banner.isSyncing)
    }
}
