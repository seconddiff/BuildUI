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

The router creates each screen's provider and handles its navigation actions. It is the only
place that knows every screen:

```swift
@MainActor @Observable
final class AppRouter {
    enum Route: Hashable { case results(quizID: Int) }

    var path: [Route] = []

    func quiz() -> some View {
        QuizView(provider: ViewStateProvider(of: Quiz()) { [weak self] navigationAction in
            switch navigationAction {
            case .showResults(let quizID): self?.path.append(.results(quizID: quizID))
            case .previousScreen: self?.path.removeLast()
            }
        })
    }

    @ViewBuilder
    func view(for route: Route) -> some View {
        switch route {
        case .results(let quizID):
            ResultsView(provider: ViewStateProvider(of: Results(), initialState: .init(quizID: quizID)) { … })
        }
    }
}

struct AppView: View {
    @State private var router = AppRouter()

    var body: some View {
        NavigationStack(path: $router.path) {
            router.quiz()
                .navigationDestination(for: AppRouter.Route.self) { router.view(for: $0) }
        }
    }
}
```

- Views only know their own provider: `QuizView` never sees the router.
- Screens that do not navigate leave `NavigationAction` out; `.navigate(to:)` then cannot be called.
- Previews and tests leave `onNavigation` out, or pass a closure that records what was asked for.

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
