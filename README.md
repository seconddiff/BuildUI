# BuildUI

A small, unidirectional architecture for SwiftUI, inspired by The Composable Architecture.

See it in a real app: [BuildUIExample](https://github.com/seconddiff/BuildUIExample), a small quiz
app that uses every piece below, with unit and UI tests.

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

Hold the provider in `@State`. SwiftUI rebuilds views often, such as a pushed screen whenever the
navigation stack changes, and each rebuild creates a new provider; `@State` keeps the first one for
as long as the screen is shown. With `let`, a screen loses its state when the user goes back to it.

- **`Updater`**: a screen's `State`, its `Action`s, and `update(_:with:)`, the only place state changes.
- **`Command`**: async work returned by `update(_:with:)`. `.run { trigger in … }` does the work and triggers an action with the result; it captures the dependencies it uses, `.run { [api] trigger in … }`. `.merge(…)` does several commands for one action. Give a command an ID with `.cancellable(id:cancelInFlight:)` and stop it with `.cancel(id:)`. A screen's commands are cancelled when its provider is freed, except those marked `.keepsRunningAfterClose()`, such as saving or uploading.
- **`DefaultStateEquatable`**: conform `State` to it when the screen can start empty, so `initialState` can be left out. It is `Equatable & DefaultInitializable`.
- **`ViewStateProvider`**: holds the state, runs the updater. Views read state and `trigger` actions; async code uses `triggerAndWait`.
- **`binding(_:onChange:)`**: a `Binding` for controls that reads state and triggers an action on change: `TextField("Name", text: provider.binding(\.name, onChange: Profile.Action.nameChanged))`.

## Installation

Add the package in Xcode (File › Add Package Dependencies…) or in `Package.swift`:

```swift
.package(url: "https://github.com/seconddiff/BuildUI", from: "0.1.0")
```

Add `BuildUI` to your app target and `BuildUITesting` to your test target. It needs iOS 17 or
macOS 14, and Xcode 26 (Swift 6.2).

## Navigation

Screens never know about each other. An updater says *where it wants to go* with a
`NavigationAction`; a router, which owns the navigation state, decides *how*.

```swift
struct Quiz: Updater {
    struct State: DefaultStateEquatable { var answer = 0, isSaving = false }
    enum Action: Equatable { case saveTapped, saved(quizID: Int), closeTapped }
    enum NavigationAction: Equatable { case showResults(quizID: Int), previousScreen }

    @Dependency(QuizClient.self) var quizClient   // see Dependencies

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
            return .run { [quizClient] trigger in
                let quizID = await quizClient.save(answer)
                await trigger(.saved(quizID: quizID))
            }
        …
        }
    }
}

ViewStateProvider(of: Quiz())   // live values
```

Updaters run on the main actor and commands run off it, so a command captures the dependencies it
uses, as `[quizClient]` does above. Without the capture, calling a dependency without `await`
inside `.run`, such as `analytics.track("saved")`, does not compile.

Replace a dependency for one provider, such as in a preview:

```swift
ViewStateProvider(of: Quiz(), withDependencies: { $0[QuizClient.self] = .previewValue })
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

## Subscriptions

Listening to something for as long as a screen is open, such as a chat connection or a store's
changes, is a `.listen` command. Start it once, with `.onLoad`:

```swift
case .appeared:
    return .listen(to: messageClient.messages(), onEach: Action.messageReceived)
        .cancellable(id: "messages", cancelInFlight: true)
```

```swift
InboxView(…)
    .onLoad { provider.trigger(.appeared) }
```

- It stops by itself when the screen closes: commands never keep their provider alive, and a freed
  provider cancels them.
- `cancelInFlight: true` makes sure starting it again replaces it instead of adding a second one.
- The stream is created while `update` runs, so the listener is in place before `trigger` returns
  and nothing sent after the action is missed. A `for await` loop inside `.run` starts listening a
  moment later, and anything sent in between is lost.
- For work that should only run while the screen is visible, such as location updates, start it
  from `.task { await provider.triggerAndWait(.appeared) }` instead: it stops when a pushed screen
  covers this one, and starts again when it comes back.
- A stream that several screens listen to must give every listener every element. A plain
  `AsyncStream` does not: its listeners split the elements between them. Make a new stream per
  call, as `messages()` does here, or share one with `share()` from swift-async-algorithms.

## Stores

Data that several screens show, such as a list and the screen that adds to it, lives in a store.
Screens never talk to each other: they all use the store, and the store tells them when the data
changes. A store is a dependency, so it is injected, replaced in tests, and never a singleton.

`Shared` holds the store's data. Every listener gets every change, from any thread:

```swift
final class QuizStore: DependencyKey {
    let quizzes = Shared<[QuizItem]>([])

    func add(title: String) async -> QuizItem {
        let quiz = QuizItem(id: await api.save(title), title: title)
        quizzes.update { $0.append(quiz) }   // every screen listening is told
        return quiz
    }

    static let liveValue = QuizStore(api: .live)
    static let testValue = QuizStore(api: .test)
}
```

In an app whose code is on the main actor by default, as new Xcode 26 apps are, mark the types a
`liveValue` is built from `nonisolated`, such as `nonisolated struct QuizAPI`. Dependencies are
created off the main actor.

A screen listens with a subscription; another just calls the store:

```swift
// QuizList
case .appeared:
    return .listen(to: quizStore.quizzes.values(), onEach: Action.quizzesChanged)
        .cancellable(id: "quizzes", cancelInFlight: true)

// QuizEditor
case .saveTapped:
    let title = state.title
    return .run { [quizStore] trigger in
        _ = await quizStore.add(title: title)
        await trigger(.saved)
    }
```

`values()` gives the value now, then every change. Each call makes a new stream, so unlike a plain
`AsyncStream`, no listener misses a change; a listener that falls behind skips to the newest value.

For things that happen rather than values that are, such as a failed sync, use `Broadcast`:

```swift
enum SyncEvent: Sendable, Equatable {
    case started, finished
    case failed(reason: String)
}

final class SyncStore: DependencyKey {
    let events = Broadcast<SyncEvent>()

    func sync() async {
        events.send(.started)
        …
    }
}

// SyncBanner
case .appeared:
    return .listen(to: syncStore.events.values(), onEach: Action.syncEventReceived)
        .cancellable(id: "sync", cancelInFlight: true)
```

| | `Shared` | `Broadcast` |
|---|---|---|
| For | values that are: the quizzes | things that happen: a failed sync |
| A new listener first gets | the value now | nothing: only what is sent from then on |
| A listener that falls behind | skips to the newest value | gets every event, in order |

### Scoped stores

Some data belongs to one flow only, such as the draft of a two-step "create gear" sheet. Give the
flow its own store when presenting it:

```swift
router.present(.gearName, withDependencies: {
    $0[GearDraftStore.self] = GearDraftStore()
})
```

- Every screen in the sheet gets that store with `@Dependency(GearDraftStore.self)`, including
  screens pushed inside it and sheets opened from it.
- Screens outside the sheet never see it.
- Opening the sheet again gives a fresh store, and closing it frees the store.

`RouterStack` builds each screen with its router's dependencies, so nothing else is needed.

Only screens the router builds get them. Create a screen's providers where the router builds it,
in `RouterStack`'s `root` or `destination`, and show other screens of the flow with the router.
A provider created later inside a view's `body`, such as for a local `.sheet(isPresented:)`, gets
the app's values instead: a different store.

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
    let provider = TestViewStateProvider(of: Quiz()) {
        $0[QuizClient.self] = QuizClient(save: { _ in 7 })
    }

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

Commands that run at the same time, such as a subscription and a load, send their actions in
whatever order they finish. Test such commands one at a time, so each test knows the order.

A screen that subscribes to something never finishes by itself. Close it first, as the user
leaving would: subscriptions stop, and commands marked `keepsRunningAfterClose()` run to the end:

```swift
await provider.trigger(.appeared)
await provider.receive(.quizzesChanged([]))
provider.close()
await provider.finish()
```

A failing step points at its line in the test:

```
State after saved(quizID: 7) is not what the test expected.
  Expected: State(isSaving: true)
    Actual: State(isSaving: false)
```
