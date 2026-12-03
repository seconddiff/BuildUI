# BuildUI: guide for AI agents

You are building a SwiftUI app with BuildUI. **Read this whole file before every task**: the model,
the rules and the architecture apply to every line you write. Then read the files in
[`agent-guide/`](agent-guide) that your task needs, from the table below, before writing code.

Follow the guide exactly: the rules exist because breaking them causes bugs that compile fine and
only show up at runtime. When this guide and your habits from other architectures (MVVM, TCA,
Redux) disagree, this guide wins.

- **Version:** BuildUI 0.3.1. Requires iOS 17 / macOS 14 and Xcode 26 (Swift 6.2).
- **Products:** `BuildUI` (app target), `BuildUITesting` (test targets only).
- **A complete, tested example app:** https://github.com/seconddiff/BuildUIExample
- **Code style:** every Swift file also follows [CODING_STANDARDS.md](CODING_STANDARDS.md): naming,
  formatting, optionals, errors, concurrency, tests. This guide wins where the two seem to disagree.

```swift
.package(url: "https://github.com/seconddiff/BuildUI", from: "0.3.1")
```

## Read for your task

| Your task | Read |
|---|---|
| Any Swift code | [CODING_STANDARDS.md](CODING_STANDARDS.md) |
| A new screen, or changing one | [screens](agent-guide/screens.md), [commands](agent-guide/commands.md), [testing](agent-guide/testing.md) |
| Async work: loading, saving, timers, search, listening | [commands](agent-guide/commands.md) |
| Data shared by screens, a store, a dependency | [dependencies-and-stores](agent-guide/dependencies-and-stores.md) |
| Talking to a server: API clients, DTOs, mappers | [data-layer](agent-guide/data-layer.md) |
| Moving between screens, sheets, going back | [navigation](agent-guide/navigation.md) |
| Feature modules, packages, entry points | [modules](agent-guide/modules.md) |
| Writing or fixing tests | [testing](agent-guide/testing.md) |
| A compiler error | [compiler-errors](agent-guide/compiler-errors.md) |
| The exact signature of a type or method | [api-reference](agent-guide/api-reference.md) |

When a task spans several rows, read every file they name. Never guess an API: look it up.

---

## The model in one paragraph

Each screen has an **`Updater`**: a struct with `State`, `Action`, an optional `NavigationAction`,
and one function, `update(_:with:)`, the only place `State` changes. The view holds a
**`ViewModel`** for that updater, reads state from it (`model.title`) and sends it actions
(`model.trigger(.saveTapped)`). Async work is never done in `update`: it returns a **`Command`**
(`.run`, `.listen`, …), the view model runs it, and the command sends results back as actions.
Navigation is an action too: `update` returns `.navigate(to: .destination)`, and the app's root
view turns that into **`Router`** calls. Services are **dependencies** (`@Dependency`), data
several screens share lives in **stores** built on `Shared` and `Broadcast`, and every screen is
tested with **`TestViewModel`**.

```
View ──trigger(action)──▶ ViewModel ──▶ Updater.update(&state, action) ──▶ Command
  ▲                          │                                               │
  └──── reads state ◀────────┘         ◀── trigger(resultAction) ◀── .run / .listen
                                       ──▶ .navigate(to:) ──▶ onNavigation ──▶ Router
```

---

## Rules

### MUST

1. **Change state only inside `update(_:with:)`.** Views never mutate state. They call
   `model.trigger(…)`, `await model.triggerAndWait(…)` or use `model.binding(…)`.
2. **Hold the view model in `@State`:** `@State var model: ViewModelOf<MyScreen>`. SwiftUI rebuilds
   pushed screens when the navigation stack changes; `@State` keeps the first view model, `let`
   silently replaces it with an empty one.
3. **Do async work in a `Command`, never in `update`.** `update` is synchronous: no `await`, no
   `Task { }`, no sleeping.
4. **Capture the dependencies a command uses:** `.run { [api] trigger in … }`. Updaters run on the
   main actor and commands run off it.
5. **Copy state into local constants before the command**, then use the constants inside it.
   `state` is `inout` and cannot be captured.
6. **Name every `NavigationAction` case after a destination**, going back included:
   `case results(quizID: Int)`, `case previousScreen`. Never `case close` or `case didSave`.
7. **Give every dependency both `liveValue` and `testValue`.** Add `previewValue` for sample data.
8. **Start long-lived listening with `.listen(to:onEach:)` plus
   `.cancellable(id:, cancelInFlight: true)`, from an action the view sends in `.onLoad`.** Only
   listening that must pause while another screen covers this one starts from `.task` instead
   ([commands](agent-guide/commands.md)).
9. **Create a screen's view model where the router builds it**: in `RouterStack`'s `root` or
   `destination` closure. Only those get scoped dependencies.
10. **In apps whose code is on the main actor by default (every new Xcode 26 app), mark plain data
    and service types `nonisolated`**: models, API clients, anything a `liveValue` is built from.
11. **Test every updater with `TestViewModel`**: describe every state change, receive every action
    and navigation, end with `await model.finish()`.

### NEVER

1. Never write `let model: ViewModelOf<…>` or `var model` without `@State` in a view.
2. Never let a screen know about another screen, a `Router`, or the app's route enum. Screens only
   know their own `NavigationAction`.
3. Never pass closures or callbacks between screens to share data. Use a store ([dependencies-and-stores](agent-guide/dependencies-and-stores.md)).
4. Never create a service inside an updater (`let api = API()`), and never use singletons
   (`API.shared`). Use `@Dependency`.
5. Never call `update(_:with:)` yourself, outside tests of pure logic.
6. Never put `Task { }` inside `.run`, and never call `trigger` from another task or callback: a
   cancelled command can then still deliver old results.
7. Never use a `for await` loop inside `.run` to listen to a store; use `.listen`, which starts
   listening before `trigger` returns, so nothing sent right after is lost.
8. Never add protocols, base types or extensions on `Updater` to share behaviour. Plain functions
   inside the updater are enough.
9. Never use `TestViewModel` in app code, or `ViewModel` to test an updater.

---

## Architecture

### Three layers

| Layer | Holds | Uses |
|---|---|---|
| **UI** | views, updaters | stores; API clients, for data only one screen shows |
| **Domain** | models, stores, business rules | API clients |
| **Data** | API clients, DTOs, mappers, the `Server` | the server, files, a database |

```
View ──actions──▶ Updater ──▶ Store ──▶ API client ──▶ Server ──▶ backend
     ◀──state───          ◀──        ◀──             ◀──        ◀──
                  domain models only           DTOs        JSON
```

1. **Dependencies point inward: UI → domain → data.** An API client never calls a store or an
   updater; a store never knows a screen.
2. **DTOs never leave the data layer.** `State`, actions, updaters and stores only see domain
   models. The API client maps before it returns ([data-layer](agent-guide/data-layer.md)).
3. **One owner per kind of data.** Data several screens use belongs to one store; data one screen
   uses belongs to that screen's `State`. Others read it, and change it only by calling its owner:
   `noteStore.save(…)`, never by writing to another screen or store.
4. **Domain models know nothing about where data comes from or how it is shown.** No server field
   names or formats, no `Codable` for the server, no formatted strings, colours or SwiftUI types.
   Formatting belongs in a computed property on `State`, or in the view.
5. **Business rules live in stores**, or in the updater when only one screen needs them: never in
   API clients.
6. **No singletons.** Everything shared is a dependency
   ([dependencies-and-stores](agent-guide/dependencies-and-stores.md)).

| The data is | Use |
|---|---|
| Shown by one screen, loaded when it opens | the API client in a command, the result in `State` |
| Shown or changed by several screens | a store that owns it, with `Shared` |
| Something that happens, for whoever listens | a store with `Broadcast` |
| Combined from several API clients, or cached with rules | a store that uses those API clients |

### Project layout

Group by feature first, named after what it does (`Notes/`), never by kind (`Views/`,
`ViewModels/`, `Services/`, `Helpers/`). A feature with its own data gets a `Data/` folder:

```
App/
  MyApp.swift            @main, AppView with the Router and RouterStack
  AppRoute.swift         enum AppRoute: Hashable, every destination in the app
Server/
  Server.swift           the HTTP client every API client uses
Notes/
  Note.swift             domain models
  NoteStore.swift        store shared by several screens
  NoteList.swift         Updater + NoteListView
  NoteEditor.swift       Updater + NoteEditorView
  Data/
    NotesAPI.swift       API client: liveValue, testValue, previewValue
    NoteDTO.swift        the server's types
    NoteMapper.swift     DTOs to domain models, and back
Tests/
  NoteListTests.swift    TestViewModel tests
  NoteMapperTests.swift  mapping tests from sample JSON
```

Put the updater and its view in the same file: the updater first, the view after it, a `#Preview`
last. When a feature grows, split it into sub-features (`Notes/Editor/`), not into layers.

---

## Decision guide

| You need | Use |
|---|---|
| Talk to a server | an API client built on `Server`, with DTOs and a mapper ([data-layer](agent-guide/data-layer.md)) |
| Show data from a server on one screen | `.run` in `.appeared`, put the result in `State` |
| Show the same data on several screens | a store with `Shared`, `.listen` on each screen |
| React to something that happens elsewhere | a store with `Broadcast`, `.listen` |
| Share a draft across the screens of one sheet | a scoped store via `present(_:withDependencies:)` |
| Search as you type | `.run` + `Task.sleep` + `.cancellable(id:, cancelInFlight: true)` |
| A timer | a `Ticker` dependency + `.listen` + `.cancellable(id:, cancelInFlight: true)` |
| Work that must finish when the user leaves | `.keepsRunningAfterClose()` |
| Two things for one action | `.merge(…)` |
| Go to another screen | a `NavigationAction` case + `.navigate(to:)`, mapped in `AppView` |
| Go back / close a sheet | `.navigate(to: .previousScreen)` → `router.back()` |
| Pull to refresh | `.refreshable { await model.triggerAndWait(.refreshRequested) }` |
| A text field, toggle, picker | `model.binding(\.value, onChange: MyScreen.Action.valueChanged)` |
| Run something once per screen | `.onLoad { model.trigger(.appeared) }` |
| Split the app into feature modules | contracts + implementation per feature, `Feature`, `router.scope` ([modules](agent-guide/modules.md)) |
| A dependency used by other modules | `DependencyInterface` in contracts, `extension X: DependencyKey` in the implementation |
| Run one feature alone | `FeatureStack(MyFeature(), root: .first)` in a preview or sandbox app |

---

## Before you finish

Check every item:

- [ ] Every view holds its view model as `@State var model: ViewModelOf<…>`.
- [ ] No state changes outside `update`; no `await` or `Task` in `update`.
- [ ] Every `.run` captures its dependencies and uses copies of state.
- [ ] Every listening command is `.listen` + `.cancellable(id:, cancelInFlight: true)`, started from
      `.onLoad` (or `.task`, to pause while covered).
- [ ] Every `NavigationAction` case is a destination; screens never touch the router.
- [ ] `AppView` maps every `NavigationAction` to a router call, using `destination`'s `router`.
- [ ] Every dependency has `liveValue` and `testValue`; types it is built from are `nonisolated`.
- [ ] Data used by more than one screen lives in a store, not passed between screens.
- [ ] DTOs stay in the data layer; API clients never call stores; models hold no formatting.
- [ ] Saves and uploads use `.keepsRunningAfterClose()`, and the screen cannot be left mid-save.
- [ ] Every updater has `TestViewModel` tests that end with `finish()` (after `close()` when it listens).
- [ ] With modules: no module imports another feature's implementation; routes carry only IDs
      and small display values, never models or dependencies.
- [ ] The code follows CODING_STANDARDS.md, including its own checklist.
- [ ] The app builds with no warnings and the tests pass.
