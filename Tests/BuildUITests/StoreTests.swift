import Testing
import BuildUI
import BuildUITesting

// MARK: - A store

struct QuizItem: Equatable, Sendable {
    let id: Int
    let title: String
}

/// Holds the quizzes every screen shows. Screens never talk to each other: they all use the store.
final class QuizStore: DependencyKey {
    let quizzes = Shared<[QuizItem]>([])
    private let save: @Sendable (String) async -> Int

    init(save: @escaping @Sendable (String) async -> Int) {
        self.save = save
    }

    /// Saves a quiz, then tells every screen about it.
    func add(title: String) async -> QuizItem {
        let quiz = QuizItem(id: await save(title), title: title)
        quizzes.update { $0.append(quiz) }
        return quiz
    }

    static let liveValue = QuizStore(save: { _ in Int.random(in: 1...1_000) })
    static let testValue = QuizStore(save: { _ in 0 })
}

// MARK: - Two screens that share it

/// Shows every quiz, and stays up to date.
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

/// Creates a quiz. It knows nothing about the list.
struct QuizEditor: Updater {
    struct State: DefaultStateEquatable {
        var title = ""
    }

    enum Action: Equatable {
        case titleChanged(String)
        case saveTapped
        case saved
    }

    enum NavigationAction: Equatable {
        case previousScreen
    }

    @Dependency(QuizStore.self) var quizStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .titleChanged(let title):
            state.title = title
            return .none
        case .saveTapped:
            let title = state.title
            return .run { trigger in
                _ = await quizStore.add(title: title)
                await trigger(.saved)
            }
            .keepsRunningAfterClose()
        case .saved:
            return .navigate(to: .previousScreen)
        }
    }
}

// MARK: - Tests

@MainActor
struct SharedTests {
    @Test func readsAndUpdates() {
        let shared = Shared(1)
        shared.update { $0 += 1 }
        #expect(shared.value == 2)
    }

    @Test func aListenerGetsTheValueNowThenEveryChange() async {
        let shared = Shared(1)
        var values = shared.values().makeAsyncIterator()

        #expect(await values.next() == 1)
        shared.update { $0 = 2 }
        #expect(await values.next() == 2)
        shared.update { $0 = 3 }
        #expect(await values.next() == 3)
    }

    @Test func everyListenerGetsEveryChange() async {
        let shared = Shared("a")
        var first = shared.values().makeAsyncIterator()
        var second = shared.values().makeAsyncIterator()
        #expect(await first.next() == "a")
        #expect(await second.next() == "a")

        shared.update { $0 = "b" }

        #expect(await first.next() == "b")   // a plain AsyncStream would give "b" to only one
        #expect(await second.next() == "b")
    }

    @Test func aSlowListenerSkipsToTheNewestValue() async {
        let shared = Shared(0)
        var values = shared.values().makeAsyncIterator()
        for number in 1...100 {
            shared.update { $0 = number }
        }
        #expect(await values.next() == 100)
    }

    @Test func manyThreadsUpdatingAtOnceLoseNothing() async {
        let shared = Shared(0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<1_000 {
                group.addTask { shared.update { $0 += 1 } }
            }
        }
        #expect(shared.value == 1_000)
    }
}

@MainActor
struct StoreTests {
    @Test func savingOnOneScreenUpdatesAnother() async {
        let store = QuizStore(save: { _ in 7 })
        let list = ViewStateProvider(of: QuizList(), withDependencies: { $0[QuizStore.self] = store })
        let editor = ViewStateProvider(of: QuizEditor(), withDependencies: { $0[QuizStore.self] = store })

        list.trigger(.appeared)
        editor.trigger(.titleChanged("Capitals"))
        await editor.triggerAndWait(.saveTapped)

        // The list hears about it through the store, a moment later.
        for _ in 0..<100 where list.titles.isEmpty {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(list.titles == ["Capitals"])
    }

    @Test func listTestedOnItsOwn() async {
        let store = QuizStore(save: { _ in 7 })
        let list = TestViewStateProvider(of: QuizList()) { $0[QuizStore.self] = store }

        await list.trigger(.appeared)
        await list.receive(.quizzesChanged([]))   // the value now

        _ = await store.add(title: "Capitals")    // any screen, or the store itself, could do this
        await list.receive(.quizzesChanged([QuizItem(id: 7, title: "Capitals")])) {
            $0.titles = ["Capitals"]
        }

        list.close()   // the user leaves: the subscription stops
        await list.finish()
    }

    @Test func editorTestedOnItsOwn() async {
        let store = QuizStore(save: { _ in 7 })
        let editor = TestViewStateProvider(of: QuizEditor()) { $0[QuizStore.self] = store }

        await editor.trigger(.titleChanged("Capitals")) { $0.title = "Capitals" }
        await editor.trigger(.saveTapped)
        await editor.receive(.saved)
        editor.receiveNavigation(to: .previousScreen)
        await editor.finish()

        #expect(store.quizzes.value == [QuizItem(id: 7, title: "Capitals")])
    }
}
