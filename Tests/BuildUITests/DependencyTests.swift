import Testing
import BuildUI
import BuildUITesting

/// A dependency used inside a command: something slow, such as an API.
struct Greeter: DependencyKey {
    var greet: @Sendable (String) async -> String

    static let liveValue = Greeter(greet: { "Hello, \($0)!" })
    static let testValue = Greeter(greet: { _ in "test greeting" })
    static let previewValue = Greeter(greet: { "Preview hello, \($0)!" })
}

/// A dependency used straight in `update`: something quick, such as an ID generator.
struct IDGenerator: DependencyKey {
    var next: @Sendable () -> Int

    static let liveValue = IDGenerator(next: { Int.random(in: 1...1_000_000) })
    static let testValue = IDGenerator(next: { 0 })
}

struct Welcome: Updater {
    struct State: DefaultStateEquatable {
        var visitID: Int?
        var message = ""
    }

    enum Action: Equatable {
        case appeared
        case welcomeTapped(name: String)
        case welcomed(String)
    }

    @Dependency(Greeter.self) var greeter
    @Dependency(IDGenerator.self) var idGenerator

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            state.visitID = idGenerator.next()
            return .none
        case .welcomeTapped(let name):
            return .run { trigger in
                await trigger(.welcomed(await greeter.greet(name)))
            }
        case .welcomed(let message):
            state.message = message
            return .none
        }
    }
}

@MainActor
struct DependencyTests {
    @Test func usesLiveValuesByDefault() async {
        let model = ViewModel(of: Welcome())
        await model.triggerAndWait(.welcomeTapped(name: "Ann"))
        #expect(model.message == "Hello, Ann!")
    }

    @Test func withDependenciesReplacesValuesInUpdateAndCommands() async {
        let model = ViewModel(of: Welcome(), withDependencies: {
            $0[Greeter.self] = Greeter(greet: { "Hi \($0)" })
            $0[IDGenerator.self] = IDGenerator(next: { 42 })
        })

        model.trigger(.appeared)
        await model.triggerAndWait(.welcomeTapped(name: "Ann"))

        #expect(model.visitID == 42)
        #expect(model.message == "Hi Ann")
    }

    @Test func eachViewModelKeepsItsOwnDependencies() async {
        let english = ViewModel(of: Welcome(), withDependencies: {
            $0[Greeter.self] = Greeter(greet: { "Hello \($0)" })
        })
        let spanish = ViewModel(of: Welcome(), withDependencies: {
            $0[Greeter.self] = Greeter(greet: { "Hola \($0)" })
        })

        await english.triggerAndWait(.welcomeTapped(name: "Ann"))
        await spanish.triggerAndWait(.welcomeTapped(name: "Ann"))

        #expect(english.message == "Hello Ann")
        #expect(spanish.message == "Hola Ann")
    }

    @Test func testViewModelUsesTheReplacedValues() async {
        let model = TestViewModel(of: Welcome()) {
            $0[Greeter.self] = Greeter(greet: { "Hi \($0)" })
            $0[IDGenerator.self] = IDGenerator(next: { 42 })
        }

        await model.trigger(.appeared) {
            $0.visitID = 42
        }
        await model.trigger(.welcomeTapped(name: "Ann"))
        await model.receive(.welcomed("Hi Ann")) {
            $0.message = "Hi Ann"
        }
        await model.finish()
    }

    @Test func testViewModelFailsWhenADependencyWasNotReplaced() async {
        let model = TestViewModel(of: Welcome())   // IDGenerator not replaced
        await withKnownIssue {
            await model.trigger(.appeared) {
                $0.visitID = 0   // testValue ran, not the live random ID
            }
        } matching: { issue in
            issue.description.contains("IDGenerator, which the test did not replace")
        }
    }

    @Test func testViewModelFailsWhenACommandUsesADependencyThatWasNotReplaced() async {
        let model = TestViewModel(of: Welcome())   // Greeter not replaced
        await withKnownIssue {
            await model.trigger(.welcomeTapped(name: "Ann"))
            await model.receive(.welcomed("test greeting")) {   // testValue ran, not the live one
                $0.message = "test greeting"
            }
        } matching: { issue in
            issue.description.contains("Greeter, which the test did not replace")
        }
        await model.finish()
    }
}
