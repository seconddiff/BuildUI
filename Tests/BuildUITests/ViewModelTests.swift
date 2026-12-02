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
struct ViewModelTests {
    @Test func startsWithInitialState() {
        let model = ViewModel(of: Counter(), initialState: .init(count: 5))
        #expect(model.count == 5)
    }

    @Test func triggerRunsTheUpdater() {
        let model = ViewModel(of: Counter())
        model.trigger(.incrementTapped)
        model.trigger(.incrementTapped)
        model.trigger(.decrementTapped)
        #expect(model.state == Counter.State(count: 1))
    }

    @Test func stateChangesStraightAwayBeforeTheCommandFinishes() {
        let model = ViewModel(of: NumberLoader(fetchNumber: { 42 }))
        model.trigger(.loadTapped)
        #expect(model.isLoading)
        #expect(model.number == nil)
    }

    @Test func commandTriggersItsResultBack() async {
        let model = ViewModel(of: NumberLoader(fetchNumber: { 42 }))
        await model.triggerAndWait(.loadTapped)
        #expect(model.state == NumberLoader.State(isLoading: false, number: 42))
    }

    @Test func viewModelOfIsTheSameType() {
        let model: ViewModelOf<Counter> = ViewModel(of: Counter())
        model.trigger(.incrementTapped)
        #expect(model.count == 1)
    }

    @Test func defaultInitializableStateStartsFromInit() {
        let model = ViewModel(of: Counter())
        #expect(model.state == Counter.State())
    }
}
