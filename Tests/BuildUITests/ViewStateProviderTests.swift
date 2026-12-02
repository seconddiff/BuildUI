import Testing
import BuildUI

struct Counter: Updater {
    struct State: Equatable {
        var count = 0
    }

    enum Action {
        case incrementTapped
        case decrementTapped
    }

    func update(_ state: inout State, with action: Action) {
        switch action {
        case .incrementTapped: state.count += 1
        case .decrementTapped: state.count -= 1
        }
    }
}

@MainActor
struct ViewStateProviderTests {
    @Test func startsWithInitialState() {
        let provider = ViewStateProvider(initialState: Counter.State(count: 5), updater: Counter())
        #expect(provider.count == 5)
    }

    @Test func triggerRunsTheUpdater() {
        let provider = ViewStateProvider(initialState: Counter.State(), updater: Counter())
        provider.trigger(.incrementTapped)
        provider.trigger(.incrementTapped)
        provider.trigger(.decrementTapped)
        #expect(provider.state == Counter.State(count: 1))
    }
}
