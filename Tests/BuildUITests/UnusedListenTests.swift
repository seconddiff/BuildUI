import BuildUI
import Testing

private struct Listener: Updater {
    struct State: DefaultStateEquatable {}
    enum Action: Equatable { case got(Int) }
    func update(_ state: inout State, with action: Action) -> Command<Self> { .none }
}

@MainActor
struct UnusedListenTests {
    @Test func aStreamNeverReadIsRemoved() {
        let shared = Shared(0)
        let events = Broadcast<Int>()
        do {
            _ = shared.values()
            _ = events.values()
        }
        #expect(shared.listenerCount == 0)
        #expect(events.listenerCount == 0)
    }

    @Test func aListenCommandNeverReturnedIsRemoved() {
        let shared = Shared(0)
        let events = Broadcast<Int>()
        do {
            _ = Command<Listener>.listen(to: shared.values(), onEach: Listener.Action.got)
            _ = Command<Listener>.listen(to: events.values(), onEach: Listener.Action.got)
        }
        #expect(shared.listenerCount == 0)
        #expect(events.listenerCount == 0)
    }
}
