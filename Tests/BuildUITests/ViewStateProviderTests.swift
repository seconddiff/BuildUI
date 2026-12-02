import Testing
import BuildUI

struct Counter: Updater {
    struct State: DefaultStateEquatable {
        var count = 0
    }

    enum Action: Equatable {
        case incrementTapped
        case decrementTapped
    }

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .incrementTapped:
            state.count += 1
            return .none
        case .decrementTapped:
            state.count -= 1
            return .none
        }
    }
}

/// A screen that loads a number from somewhere slow, such as an API.
struct NumberLoader: Updater {
    struct State: DefaultStateEquatable {
        var isLoading = false
        var number: Int?
    }

    enum Action: Equatable {
        case loadTapped
        case numberLoaded(Int)
    }

    /// The dependency. Tests pass a stub; the app would pass the real API call.
    let fetchNumber: @Sendable () async -> Int

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .loadTapped:
            state.isLoading = true
            return .run { trigger in
                let number = await fetchNumber()
                await trigger(.numberLoaded(number))
            }
        case .numberLoaded(let number):
            state.isLoading = false
            state.number = number
            return .none
        }
    }
}

@MainActor
struct ViewStateProviderTests {
    @Test func startsWithInitialState() {
        let provider = ViewStateProvider(of: Counter(), initialState: .init(count: 5))
        #expect(provider.count == 5)
    }

    @Test func triggerRunsTheUpdater() {
        let provider = ViewStateProvider(of: Counter())
        provider.trigger(.incrementTapped)
        provider.trigger(.incrementTapped)
        provider.trigger(.decrementTapped)
        #expect(provider.state == Counter.State(count: 1))
    }

    @Test func stateChangesStraightAwayBeforeTheCommandFinishes() {
        let provider = ViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
        provider.trigger(.loadTapped)
        #expect(provider.isLoading)
        #expect(provider.number == nil)
    }

    @Test func commandTriggersItsResultBack() async {
        let provider = ViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
        await provider.triggerAndWait(.loadTapped)
        #expect(provider.state == NumberLoader.State(isLoading: false, number: 42))
    }

    @Test func viewStateProviderOfIsTheSameType() {
        let provider: ViewStateProviderOf<Counter> = ViewStateProvider(of: Counter())
        provider.trigger(.incrementTapped)
        #expect(provider.count == 1)
    }

    @Test func defaultInitializableStateStartsFromInit() {
        let provider = ViewStateProvider(of: Counter())
        #expect(provider.state == Counter.State())
    }
}
