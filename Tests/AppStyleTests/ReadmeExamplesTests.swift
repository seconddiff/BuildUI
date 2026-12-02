import SwiftUI
import Testing
import BuildUI
import BuildUITesting

// The README's examples, as a user would paste them into a new Xcode 26 app.

struct Counter: Updater {
    struct State: DefaultStateEquatable {
        var count = 0
    }

    enum Action {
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

struct CounterView: View {
    @State var provider: ViewStateProviderOf<Counter>

    var body: some View {
        Text("\(provider.count)")
        Button("+") { provider.trigger(.incrementTapped) }
    }
}

struct QuizClient: DependencyKey {
    var save: @Sendable (Int) async -> Int

    static let liveValue = QuizClient(save: { _ in Int.random(in: 1...100) })
    static let testValue = QuizClient(save: { _ in 0 })
}

struct Quiz: Updater {
    struct State: DefaultStateEquatable {
        var answer = 0
        var isSaving = false
    }

    enum Action: Equatable {
        case saveTapped
        case saved(quizID: Int)
    }

    enum NavigationAction: Equatable {
        case showResults(quizID: Int)
        case previousScreen
    }

    @Dependency(QuizClient.self) var quizClient

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            state.isSaving = true
            let answer = state.answer
            return .run { [quizClient] trigger in
                let quizID = await quizClient.save(answer)
                await trigger(.saved(quizID: quizID))
            }
        case .saved(let quizID):
            state.isSaving = false
            return .navigate(to: .showResults(quizID: quizID))
        }
    }
}

struct QuizItem: Equatable, Sendable {
    let id: Int
    let title: String
}

/// The app's own API type, which a `liveValue` is built from: `nonisolated`, as the README says.
nonisolated struct QuizAPI {
    var save: @Sendable (String) async -> Int

    static let live = QuizAPI(save: { _ in Int.random(in: 1...100) })
    static let test = QuizAPI(save: { _ in 0 })
}

final class QuizStore: DependencyKey {
    let quizzes = Shared<[QuizItem]>([])
    let api: QuizAPI

    init(api: QuizAPI) {
        self.api = api
    }

    func add(title: String) {
        quizzes.update { $0.append(QuizItem(id: $0.count, title: title)) }
    }

    static let liveValue = QuizStore(api: .live)
    static let testValue = QuizStore(api: .test)
}

struct QuizList: Updater {
    struct State: DefaultStateEquatable {
        var titles: [String] = []
    }

    enum Action: Equatable {
        case appeared
        case quizzesChanged([QuizItem])
    }

    @Dependency(QuizStore.self) var quizStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .listen(to: quizStore.quizzes.values(), onEach: Action.quizzesChanged)
                .cancellable(id: "quizzes", cancelInFlight: true)
        case .quizzesChanged(let quizzes):
            state.titles = quizzes.map(\.title)
            return .none
        }
    }
}

enum AppRoute: Hashable {
    case results(quizID: Int)
}

struct AppView: View {
    @State private var router = Router<AppRoute>()

    var body: some View {
        RouterStack(router) {
            CounterView(provider: ViewStateProvider(of: Counter()))
        } destination: { route, _ in
            switch route {
            case .results(let quizID): Text("Results \(quizID)")
            }
        }
    }
}

struct ReadmeExamplesTests {
    @Test func counter() async {
        let provider = TestViewStateProvider(of: Counter())
        await provider.trigger(.incrementTapped) { $0.count = 1 }
        await provider.finish()
    }

    @Test func savingShowsResults() async {
        let provider = TestViewStateProvider(of: Quiz()) {
            $0[QuizClient.self] = QuizClient(save: { _ in 7 })
        }
        await provider.trigger(.saveTapped) { $0.isSaving = true }
        await provider.receive(.saved(quizID: 7)) { $0.isSaving = false }
        provider.receiveNavigation(to: .showResults(quizID: 7))
        await provider.finish()
    }

    @Test func listFollowsTheStore() async {
        let store = QuizStore(api: .test)
        let list = TestViewStateProvider(of: QuizList()) { $0[QuizStore.self] = store }
        await list.trigger(.appeared)
        await list.receive(.quizzesChanged([]))
        store.add(title: "Capitals")
        await list.receive(.quizzesChanged([QuizItem(id: 0, title: "Capitals")])) {
            $0.titles = ["Capitals"]
        }
        list.close()
        await list.finish()
    }
}
