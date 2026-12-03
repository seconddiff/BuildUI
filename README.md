# BuildUI

A small, unidirectional architecture for SwiftUI, inspired by The Composable Architecture.

See it in a real app: [BuildUIExample](https://github.com/seconddiff/BuildUIExample), a small quiz
app that uses every piece below, with unit and UI tests.

Building with an AI agent? Point it at [AGENT_GUIDE.md](AGENT_GUIDE.md), the rules, architecture
and checklist for building with BuildUI, and [CODING_STANDARDS.md](CODING_STANDARDS.md), how the
Swift code itself looks. The guide is short on purpose: the agent reads it before every task, and
it says which topic files in [agent-guide/](agent-guide) to read for the task at hand. Both are
written for agents and people alike. For example, add these lines to your app's `AGENTS.md` or
`CLAUDE.md`:

```
Follow https://github.com/seconddiff/BuildUI/blob/main/AGENT_GUIDE.md
Follow https://github.com/seconddiff/BuildUI/blob/main/CODING_STANDARDS.md
```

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
    @State var model: ViewModelOf<Counter>

    var body: some View {
        Text("\(model.count)")
        Button("+") { model.trigger(.incrementTapped) }
    }
}

CounterView(model: ViewModel(of: Counter()))
CounterView(model: ViewModel(of: Counter(), initialState: .init(count: 99)))  // e.g. previews
```

Hold the view model in `@State`. SwiftUI rebuilds views often, such as a pushed screen whenever the
navigation stack changes, and each rebuild creates a new view model; `@State` keeps the first one for
as long as the screen is shown. With `let`, a screen loses its state when the user goes back to it.

- **`Updater`**: a screen's `State`, its `Action`s, and `update(_:with:)`, the only place state changes.
- **`Command`**: async work returned by `update(_:with:)`. `.run { trigger in … }` does the work and triggers an action with the result; it captures the dependencies it uses, `.run { [api] trigger in … }`. `.merge(…)` does several commands for one action. Give a command an ID with `.cancellable(id:cancelInFlight:)` and stop it with `.cancel(id:)`. A screen's commands are cancelled when its view model is freed, except those marked `.keepsRunningAfterClose()`, such as saving or uploading.
- **`DefaultStateEquatable`**: conform `State` to it when the screen can start empty, so `initialState` can be left out. It is `Equatable & DefaultInitializable`.
- **`ViewModel`**: holds the state, runs the updater. Views read state and `trigger` actions; async code uses `triggerAndWait`.
- **`binding(_:onChange:)`**: a `Binding` for controls that reads state and triggers an action on change: `TextField("Name", text: model.binding(\.name, onChange: Profile.Action.nameChanged))`.

## Installation

Add the package in Xcode (File › Add Package Dependencies…) or in `Package.swift`:

```swift
.package(url: "https://github.com/seconddiff/BuildUI", from: "0.3.3")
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
            QuizView(model: ViewModel(of: Quiz()) { navigationAction in
                switch navigationAction {
                case .showResults(let quizID): router.push(.results(quizID: quizID))
                case .previousScreen: router.back()
                }
            })
        } destination: { route, router in   // the router of the stack this screen is in
            switch route {
            case .results(let quizID):
                ResultsView(model: ViewModel(of: Results(), initialState: .init(quizID: quizID)) { navigationAction in
                    switch navigationAction {
                    case .settings: router.present(.settings)
                    case .previousScreen: router.back()
                    }
                })
            case .settings:
                SettingsView(model: ViewModel(of: Settings()) { _ in router.back() })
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

- Views only know their own view model: `QuizView` never sees the router.
- Navigation is plain state: `router.path` can be tested, saved, or set from a deep link with
  `Router(path: [...])`. A deep link comes from outside the app: build routes only from values you
  have checked, and make every screen cope with an ID that does not exist.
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

ViewModel(of: Quiz())   // live values
```

Updaters run on the main actor and commands run off it, so a command captures the dependencies it
uses, as `[quizClient]` does above. Without the capture, calling a dependency without `await`
inside `.run`, such as `analytics.track("saved")`, does not compile.

Replace a dependency for one view model, such as in a preview:

```swift
ViewModel(of: Quiz(), withDependencies: { $0[QuizClient.self] = .previewValue })
```

In tests, replace every dependency the test uses. One that is used without being replaced fails
the test, at the line that created the test view model, and its `testValue` runs instead, so a test
never reaches a live service:

```swift
let model = TestViewModel(of: Quiz()) {
    $0[QuizClient.self] = QuizClient(save: { _ in 7 })
}
```

Each view model keeps the dependencies it was created with, and runs `update` and every command
with them, so replacements never leak from one view model or test to another.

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
    .onLoad { model.trigger(.appeared) }
```

- It stops by itself when the screen closes: commands never keep their view model alive, and a freed
  view model cancels them.
- `cancelInFlight: true` makes sure starting it again replaces it instead of adding a second one.
- The stream is created while `update` runs, so the listener is in place before `trigger` returns
  and nothing sent after the action is missed. A `for await` loop inside `.run` starts listening a
  moment later, and anything sent in between is lost.
- For work that should only run while the screen is visible, such as location updates, start it
  from `.task { await model.triggerAndWait(.appeared) }` instead: it stops when a pushed screen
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
    private let api: QuizAPI   // the server's quizzes, with `live` and `test` values

    init(api: QuizAPI) {
        self.api = api
    }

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
`liveValue` is built from `nonisolated`, such as `nonisolated struct QuizAPI`. `liveValue` and
`testValue` are not tied to the main actor, so they cannot be built from a type that is: the
compiler says "main actor-isolated default value in a nonisolated context".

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

Only screens the router builds get them. Create a screen's view models where the router builds it,
in `RouterStack`'s `root` or `destination`, and show other screens of the flow with the router.
A view model created later inside a view's `body`, such as for a local `.sheet(isPresented:)`, gets
the app's values instead: a different store.

## Architecture

An app built with BuildUI has three layers, and each depends only on the one below it:

| Layer | Holds |
|---|---|
| UI | Views and their updaters |
| Domain | Models, stores and business rules |
| Data | API clients, the server's types (DTOs), mappers, and a `Server` that sends requests |

Updaters and stores only ever see the app's own models. An API client is a dependency like any
other: its live value calls the server and maps the answer, its test and preview values return
models directly. So tests and previews never touch the network.

The [agent guide](AGENT_GUIDE.md) has the rules, and
[agent-guide/data-layer.md](agent-guide/data-layer.md) the templates. The example app does it all: a
[`Networking`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/Networking) package with `Server`, the quiz data layer in
[`QuizKitImplementation`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/QuizKitImplementation/Sources/QuizKitImplementation/Data), and a
[`PretendBackend`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/PretendBackend) that answers in JSON until there is a real server.

## Modularization

A large app can be split into modules, one per feature, so features build and run on their own,
and cannot reach into each other. Each feature has two modules:

- **Contracts**, such as `Gear`: what other modules may know about the feature. Its routes, and
  any dependency other features use. It imports nothing, or BuildUI when it declares a
  `DependencyInterface`.
- **Implementation**, such as `GearImplementation`: its screens, stores and live values. Only the
  app imports it.

```
Gear/                    GearRoute, GearExit, GearClient (DependencyInterface)
GearImplementation/      GearFeature (the entry point), screens, GearClient's liveValue
App/                     AppRoute, AppView: the only code that knows every feature
```

### Entry points

The contracts declare where the feature can be opened, and where it can lead outside itself:

```swift
// Gear
public enum GearRoute: Hashable, Sendable {
    case list
    case details(gearID: Int)          // routes carry IDs, never dependencies
}
public enum GearExit: Sendable {
    case userProfile(userID: Int)
}
```

The implementation conforms to `Feature`: it builds the screen for each route, and navigates with a
`FeatureRouter`, which only knows the feature's own routes:

```swift
// GearImplementation
public struct GearFeature: Feature {
    public init() {}

    public func view(for route: GearRoute, router: FeatureRouter<GearRoute, GearExit>) -> some View {
        switch route {
        case .list:
            GearListView(model: ViewModel(of: GearList()) { navigationAction in
                switch navigationAction {
                case .details(let id): router.push(.details(gearID: id))      // inside the feature
                case .owner(let id): router.exit(.userProfile(userID: id))    // the app decides
                }
            })
        case .details(let id):
            GearDetailsView(…)
        }
    }
}
```

The app wraps each feature's routes in its own, and shows each feature with `router.scope`. A
pushed `.details(gearID: 7)` lands in the app's path as `.gear(.details(gearID: 7))`, so every
feature shares one navigation stack:

```swift
enum AppRoute: Hashable {
    case gear(GearRoute)
    case profile(ProfileRoute)
}

RouterStack(router) {
    screen(for: .gear(.list), router: router)
} destination: { route, router in
    screen(for: route, router: router)
}

@ViewBuilder
func screen(for route: AppRoute, router: Router<AppRoute>) -> some View {
    switch route {
    case .gear(let route):
        GearFeature().view(for: route, router: router.scope(AppRoute.gear) { exit in
            switch exit {
            case .userProfile(let id): router.push(.profile(.details(userID: id)))
            }
        })
    case .profile(let route):
        ProfileFeature().view(for: route, router: router.scope(AppRoute.profile))   // no exits
    }
}
```

`FeatureRouter` has `push`, `present` (with scoped dependencies), `pop`, `dismiss`, `back` and
`exit`. A feature whose flow needs a scoped store offers a function for it, as
`CreateQuizFeature.newDraft` does in the example app:
`router.present(.createQuiz(.details), withDependencies: CreateQuizFeature.newDraft)`.

### Dependencies across modules

A dependency other features use is declared in the contracts as a `DependencyInterface`: test and
preview values only. The implementation adds the live value:

```swift
// Gear
public struct GearClient: DependencyInterface {
    public var gearCount: @Sendable (_ userID: Int) async throws -> Int
    public init(gearCount: …) { … }
    public static let testValue = GearClient(gearCount: { _ in 0 })
}

// GearImplementation, its own package: `@retroactive` (leave it out if Gear is in the same package)
extension GearClient: @retroactive DependencyKey {
    public static let liveValue = GearClient(gearCount: { try await GearAPI().count(for: $0) })
}

// ProfileImplementation imports only Gear
@Dependency(GearClient.self) var gearClient
```

The app gets the live value because it links `GearImplementation`. If no linked module provides
one, the app stops the first time it is read, saying what is missing, rather than quietly using
`testValue`. Tests and previews never need the implementation.

### Running one feature

`FeatureStack` runs a feature on its own, in a preview or in a small sandbox app that links only
that feature's modules. Its exits go to `onExit`, and `withDependencies:` fills in dependencies
whose implementation is not linked:

```swift
#Preview {
    FeatureStack(GearFeature(), root: .list) { exit in
        print("Gear wants to leave:", exit)
    } withDependencies: {
        $0[ProfileClient.self] = .previewValue
    }
}
```

### Package layout

Make every module its own local Swift package, compiled like the app, so each can be opened,
built and tested on its own, and a package's dependencies say exactly which modules it may
import. See the example app's [`Modules/`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules):

```
Modules/
  Gear/Package.swift                  contracts; depends on nothing, or BuildUI
  GearImplementation/Package.swift    depends on ../Gear, BuildUI; has the tests
  ProfileImplementation/Package.swift depends on ../Profile and ../Gear: Gear's contracts only
```

```swift
let settings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),   // like a new Xcode 26 app
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

// Modules/GearImplementation/Package.swift
let package = Package(
    name: "GearImplementation",
    platforms: [.iOS(.v17)],
    products: [.library(name: "GearImplementation", targets: ["GearImplementation"])],
    dependencies: [
        .package(url: "https://github.com/seconddiff/BuildUI", from: "0.3.3"),
        .package(path: "../Gear"),
    ],
    targets: [
        .target(
            name: "GearImplementation",
            dependencies: [.product(name: "BuildUI", package: "BuildUI"), .product(name: "Gear", package: "Gear")],
            swiftSettings: settings
        ),
        .testTarget(
            name: "GearImplementationTests",
            dependencies: ["GearImplementation", .product(name: "BuildUITesting", package: "BuildUI")],
            swiftSettings: settings
        ),
    ]
)
```

Rules that keep modules apart:

- A module imports other features' contracts, never their implementations. Only the app imports
  implementations.
- Routes and exits carry IDs and display data, never dependencies or closures.
- Contracts hold only what another module uses. Everything else stays `internal` in the
  implementation, which makes only its `Feature` and live values `public`.
- Shared domain code, such as models and stores every feature reads, goes in its own module, with
  stores as `DependencyInterface`s.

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
    QuizView(model: ViewModel(of: Quiz()))
}

#Preview("Saving") {   // one particular state
    QuizView(model: ViewModel(of: Quiz(), initialState: .init(isSaving: true)))
}

#Preview("Whole app") {   // every screen the router creates uses preview values too
    AppView()
}
```

Previews never reach live services. `withDependencies:` still replaces a value for one preview.

## Testing

Add the `BuildUITesting` library to your test target, and test an updater step by step with
`TestViewModel`. Each step describes how the state should change; anything the test did
not describe fails it.

```swift
import BuildUITesting
import Testing

@MainActor @Test func savingShowsResults() async {
    let model = TestViewModel(of: Quiz()) {
        $0[QuizClient.self] = QuizClient(save: { _ in 7 })
    }

    await model.trigger(.saveTapped) {        // like a tap in the view
        $0.isSaving = true
    }
    await model.receive(.saved(quizID: 7)) {  // the action the command triggered
        $0.isSaving = false
    }
    model.receiveNavigation(to: .showResults(quizID: 7))
    await model.finish()                      // fails if anything was left unchecked
}
```

Commands that run at the same time, such as a subscription and a load, send their actions in
whatever order they finish. Test such commands one at a time, so each test knows the order.

A screen that subscribes to something never finishes by itself. Close it first, as the user
leaving would: subscriptions stop, and commands marked `keepsRunningAfterClose()` run to the end:

```swift
await model.trigger(.appeared)
await model.receive(.quizzesChanged([]))
model.close()
await model.finish()
```

A failing step points at its line in the test:

```
State after saved(quizID: 7) is not what the test expected.
  Expected: State(answer: 0, isSaving: true)
    Actual: State(answer: 0, isSaving: false)
```
