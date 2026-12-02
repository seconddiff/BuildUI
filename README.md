# BuildUI

A small, unidirectional architecture for SwiftUI, inspired by The Composable Architecture.

```swift
struct Counter: Updater {
    struct State: DefaultStateEquatable { var count = 0 }
    enum Action { case incrementTapped, decrementTapped }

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

CounterView(provider: ViewStateProvider(of: Counter()))
CounterView(provider: ViewStateProvider(of: Counter(), initialState: .init(count: 99)))  // e.g. previews
```

- **`Updater`**: a screen's `State`, its `Action`s, and `update(_:with:)`, the only place state changes.
- **`Command`**: async work returned by `update(_:with:)`. `.run { trigger in … }` does the work and triggers an action with the result. Give it an ID with `.cancellable(id:cancelInFlight:)` and stop it with `.cancel(id:)`. A screen's commands are cancelled when its provider is freed, except those marked `.keepsRunningAfterClose()`, such as saving or uploading.
- **`DefaultStateEquatable`**: conform `State` to it when the screen can start empty, so `initialState` can be left out. It is `Equatable & DefaultInitializable`.
- **`ViewStateProvider`**: holds the state, runs the updater. Views read state and `trigger` actions; async code uses `triggerAndWait`.
- **`binding(_:onChange:)`**: a `Binding` for controls that reads state and triggers an action on change: `TextField("Name", text: provider.binding(\.name, onChange: Profile.Action.nameChanged))`.

## Navigation

Screens never know about each other. An updater says *where it wants to go* with a
`NavigationAction`; a router, which owns the navigation state, decides *how*.

```swift
struct Quiz: Updater {
    struct State: DefaultStateEquatable { var isSaving = false }
    enum Action { case saveTapped, saved(quizID: Int), closeTapped }
    enum NavigationAction { case showResults(quizID: Int), previousScreen }

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            state.isSaving = true
            return .run { trigger in
                let quizID = await api.save()
                await trigger(.saved(quizID: quizID))
            }
        case .saved(let quizID):
            state.isSaving = false
            return .navigate(to: .showResults(quizID: quizID))
        case .closeTapped:
            return .navigate(to: .previousScreen)
        }
    }
}
```

A `Router` owns the navigation state, and `RouterStack` shows it. Where the router is created is
the one place that knows every screen:

```swift
enum AppRoute: Hashable {
    case results(quizID: Int)
    case settings
}

struct AppView: View {
    @State private var router = Router<AppRoute>()

    var body: some View {
        RouterStack(router) {
            QuizView(provider: ViewStateProvider(of: Quiz()) { navigationAction in
                switch navigationAction {
                case .showResults(let quizID): router.push(.results(quizID: quizID))
                case .previousScreen: router.back()
                }
            })
        } destination: { route, router in   // the router of the stack this screen is in
            switch route {
            case .results(let quizID):
                ResultsView(provider: ViewStateProvider(of: Results(), initialState: .init(quizID: quizID)) { navigationAction in
                    switch navigationAction {
                    case .settings: router.present(.settings)
                    case .previousScreen: router.back()
                    }
                })
            case .settings:
                SettingsView(provider: ViewStateProvider(of: Settings()) { _ in router.back() })
            }
        }
    }
}
```

| Router call | Does |
|---|---|
| `push(_:)` / `pop()` / `popToRoot()` | Moves within the current stack. |
| `present(_:as:)` | Shows a route in a `.sheet` (default) or `.fullScreenCover`, with its own stack and router. |
| `dismiss()` | Closes the sheet or cover the router runs in. |
| `back()` | Pops, or closes the sheet on its first screen. Map `previousScreen` to it, and a screen works the same pushed or presented. |

- Views only know their own provider: `QuizView` never sees the router.
- Navigation is plain state: `router.path` can be tested, saved, or set from a deep link with `Router(path: [...])`.
- Screens that do not navigate leave `NavigationAction` out; `.navigate(to:)` then cannot be called.
- Previews and tests leave `onNavigation` out, or pass a closure that records what was asked for.

## Dependencies

A dependency is its own key: conform it to `DependencyKey`, and give the value the app uses and a
harmless value for tests. Updaters read it with `@Dependency`, so nobody has to pass it in.

```swift
struct QuizClient: DependencyKey {
    var save: @Sendable (Int) async -> Int

    static let liveValue = QuizClient(save: { answer in await API.save(answer) })
    static let testValue = QuizClient(save: { _ in 0 })
}

struct Quiz: Updater {
    @Dependency(QuizClient.self) var quizClient

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            let answer = state.answer
            return .run { trigger in
                let quizID = await quizClient.save(answer)
                await trigger(.saved(quizID: quizID))
            }
        …
        }
    }
}

ViewStateProvider(of: Quiz())   // live values
```

Replace a dependency for one provider, such as in a preview:

```swift
ViewStateProvider(of: Quiz(), withDependencies: { $0[QuizClient.self] = .preview })
```

In tests, replace every dependency the test uses. One that is used without being replaced fails
the test, at the line that created the test provider, and its `testValue` runs instead, so a test
never reaches a live service:

```swift
let provider = TestViewStateProvider(of: Quiz()) {
    $0[QuizClient.self] = QuizClient(save: { _ in 7 })
}
```

Each provider keeps the dependencies it was created with, and runs `update` and every command
with them, so replacements never leak from one provider or test to another.

## Previews

Previews run the screen's real logic, so you can tap through it in the canvas. In Xcode Previews
every dependency uses its `previewValue`, which is its `testValue` unless you give it sample data:

```swift
struct QuizClient: DependencyKey {
    …
    static let previewValue = QuizClient(save: { _ in
        try? await Task.sleep(for: .seconds(1))   // shows the saving state for a moment
        return 7
    })
}

#Preview {
    QuizView(provider: ViewStateProvider(of: Quiz()))
}

#Preview("Saving") {   // one particular state
    QuizView(provider: ViewStateProvider(of: Quiz(), initialState: .init(isSaving: true)))
}

#Preview("Whole app") {   // every screen the router creates uses preview values too
    AppView()
}
```

Previews never reach live services. `withDependencies:` still replaces a value for one preview.

## Testing

Add the `BuildUITesting` library to your test target, and test an updater step by step with
`TestViewStateProvider`. Each step describes how the state should change; anything the test did
not describe fails it.

```swift
import Testing
import BuildUITesting

@MainActor @Test func savingShowsResults() async {
    let provider = TestViewStateProvider(of: Quiz(api: .stub(quizID: 7)))

    await provider.trigger(.saveTapped) {        // like a tap in the view
        $0.isSaving = true
    }
    await provider.receive(.saved(quizID: 7)) {  // the action the command triggered
        $0.isSaving = false
    }
    provider.receiveNavigation(to: .showResults(quizID: 7))
    await provider.finish()                      // fails if anything was left unchecked
}
```

A failing step points at its line in the test:

```
State after .saved(quizID: 7) is not what the test expected.
  Expected: State(isSaving: true)
    Actual: State(isSaving: false)
```
