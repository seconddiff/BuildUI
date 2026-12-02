# BuildUI: guide for AI agents

You are building a SwiftUI app with BuildUI. This file is the complete set of rules and templates.
Follow it exactly: the rules exist because breaking them causes bugs that compile fine and only show
up at runtime. When this guide and your habits from other architectures (MVVM, TCA, Redux) disagree,
this guide wins.

- **Version:** BuildUI 0.3.0. Requires iOS 17 / macOS 14 and Xcode 26 (Swift 6.2).
- **Products:** `BuildUI` (app target), `BuildUITesting` (test targets only).
- **A complete, tested example app:** https://github.com/seconddiff/BuildUIExample
- **Code style:** every Swift file also follows [CODING_STANDARDS.md](CODING_STANDARDS.md): naming,
  formatting, optionals, errors, concurrency, tests. This guide wins where the two seem to disagree.

```swift
.package(url: "https://github.com/seconddiff/BuildUI", from: "0.3.0")
```

---

## 1. The model in one paragraph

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

## 2. Rules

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
   `.cancellable(id:, cancelInFlight: true)`, from an action the view sends in `.onLoad`.**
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
3. Never pass closures or callbacks between screens to share data. Use a store (section 6).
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

## 3. Architecture

### 3.1 Three layers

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
   models. The API client maps before it returns (section 7).
3. **One owner per kind of data.** Data several screens use belongs to one store; data one screen
   uses belongs to that screen's `State`. Others read it, and change it only by calling its owner:
   `noteStore.save(…)`, never by writing to another screen or store.
4. **Domain models know nothing about where data comes from or how it is shown.** No server field
   names or formats, no `Codable` for the server, no formatted strings, colours or SwiftUI types.
   Formatting belongs in a computed property on `State`, or in the view.
5. **Business rules live in stores**, or in the updater when only one screen needs them: never in
   API clients.
6. **No singletons.** Everything shared is a dependency (section 6).

| The data is | Use |
|---|---|
| Shown by one screen, loaded when it opens | the API client in a command, the result in `State` |
| Shown or changed by several screens | a store that owns it, with `Shared` |
| Something that happens, for whoever listens | a store with `Broadcast` |
| Combined from several API clients, or cached with rules | a store that uses those API clients |

### 3.2 Project layout

Group by feature first, named after what it does (`Notes/`), never by kind (`Views/`,
`ViewModels/`, `Services/`, `Helpers/`). A feature with its own data gets a `Data/` folder:

```
App/
  MyApp.swift            @main, AppView with the Router and RouterStack
  AppRoute.swift         enum AppRoute: Hashable, every destination in the app
Server/
  Server.swift           the HTTP client every API client uses (section 7.2)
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

## 4. A screen

### 4.1 Template

```swift
import BuildUI
import SwiftUI

struct NoteEditor: Updater {
    struct State: Equatable {
        let noteID: Note.ID            // what the screen is about: given when it is created
        var text = ""
        var isSaving = false
        var errorMessage: String?

        var canSave: Bool { !text.isEmpty && !isSaving }   // derived values: computed properties
    }

    enum Action: Equatable {
        case appeared
        case textChanged(String)
        case saveTapped                  // name user actions after what the user did
        case saved                       // name command results after what happened
        case saveFailed(String)
    }

    enum NavigationAction: Equatable {
        case previousScreen
    }

    @Dependency(NoteStore.self) var noteStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            state.text = noteStore.notes.value.first { $0.id == state.noteID }?.text ?? ""
            return .none

        case .textChanged(let text):
            state.text = text
            return .none

        case .saveTapped:
            state.isSaving = true
            state.errorMessage = nil
            let id = state.noteID, text = state.text            // rule 5: copy state first
            return .run { [noteStore] trigger in                 // rule 4: capture dependencies
                do {
                    try await noteStore.save(id: id, text: text)
                    await trigger(.saved)
                } catch {
                    await trigger(.saveFailed("Could not save."))
                }
            }
            .keepsRunningAfterClose()                            // a save must not stop halfway

        case .saved:
            state.isSaving = false
            return .navigate(to: .previousScreen)

        case .saveFailed(let message):
            state.isSaving = false
            state.errorMessage = message
            return .none
        }
    }
}

struct NoteEditorView: View {
    @State var model: ViewModelOf<NoteEditor>                    // rule 2: @State, always

    var body: some View {
        Form {
            TextField("Note", text: model.binding(\.text, onChange: NoteEditor.Action.textChanged))
            if let errorMessage = model.errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        }
        .navigationBarBackButtonHidden(model.isSaving)
        .toolbar {
            Button("Save") { model.trigger(.saveTapped) }
                .disabled(!model.canSave)
        }
        .onLoad { model.trigger(.appeared) }
    }
}

#Preview {
    NavigationStack {
        NoteEditorView(model: ViewModel(of: NoteEditor(), initialState: .init(noteID: 1)))
    }
}
```

### 4.2 State

- `State` holds everything the view shows, and nothing else. Derived values are computed
  properties on `State`.
- Make it `Equatable`: tests need it.
- When the screen can start empty, conform it to **`DefaultStateEquatable`** (`Equatable` and
  `init()`): then `initialState` can be left out, `ViewModel(of: MyScreen())`.
- When the screen needs input (an ID, a score), give `State` `let` properties and no defaults for
  them, and pass `initialState: .init(noteID: id)`.
- Pass IDs between screens, not whole models. The screen reads the model from a store.

### 4.3 Actions

- `Action` should be `Equatable` (`TestViewModel.receive` requires it).
- User actions: `…Tapped`, `…Changed(value)`, `appeared`. Command results: `…Loaded(value)`,
  `saved`, `…Failed(message)`.
- Every `case` returns a `Command`, usually `.none`.

### 4.4 The view

- Read state through the view model directly: `model.text`, not `model.state.text`.
- Send actions: `model.trigger(.saveTapped)`. In `.task` and `.refreshable`, use
  `await model.triggerAndWait(.refreshRequested)`, which waits for the command to finish.
- Run something once when the screen first appears: `.onLoad { model.trigger(.appeared) }`. Use
  `.onLoad`, not `.onAppear`, which runs again every time the user comes back to the screen.

### 4.5 Bindings

Controls write through actions. Pass the action case with its full type:

```swift
TextField("Title", text: model.binding(\.title, onChange: MyScreen.Action.titleChanged))
Toggle("Done", isOn: model.binding(\.isDone, onChange: MyScreen.Action.doneToggled))
Picker("Answer", selection: model.binding(\.choice, onChange: MyScreen.Action.choiceChanged)) { … }
TextField("Answer \(i)", text: model.binding(\.answers[i]) { .answerChanged(index: i, text: $0) })
.sheet(isPresented: model.binding(\.isShowingHelp, onChange: MyScreen.Action.helpShownChanged)) { … }
```

`MyScreen.Action.titleChanged` compiles; `.titleChanged` alone does not. Each binding's action must
set the value in `update` (`state.title = title`), or the control will not change.

---

## 5. Commands

Every `update` returns one `Command<Self>`:

| Command | Use it for |
|---|---|
| `.none` | nothing to do |
| `.run { [deps] trigger in … }` | async work; send results with `await trigger(.action)` |
| `.listen(to: stream, onEach: Action.case)` | an action for every value of an `AsyncStream`, for as long as it runs |
| `.navigate(to: .destination)` | ask to go somewhere (section 8) |
| `.cancel(id:)` | stop running commands with that ID |
| `.merge(a, b, …)` | several commands for one action, in order |

Modifiers:

| Modifier | Effect |
|---|---|
| `.cancellable(id: "search")` | gives it an ID, so `.cancel(id: "search")` can stop it |
| `.cancellable(id: "search", cancelInFlight: true)` | also stops any running command with that ID first: only the newest runs |
| `.keepsRunningAfterClose()` | keeps running when the screen closes (saving, uploading) |

Lifetime: a screen's commands are cancelled when its view model is freed (the screen closes),
except `keepsRunningAfterClose()` ones. A cancelled command's `trigger` does nothing. A command
that keeps running after close still does its work, but its actions are dropped, because the screen
is gone: put the result in a store if other screens need it.

### Recipes

```swift
// Load once.
case .appeared:
    state.isLoading = true
    return .run { [api] trigger in
        do { await trigger(.loaded(try await api.fetchNotes())) }
        catch { await trigger(.loadFailed("Could not load.")) }
    }

// Search as you type, debounced: each keystroke replaces the previous search.
case .queryChanged(let query):
    state.query = query
    return .run { [api] trigger in
        try? await Task.sleep(for: .milliseconds(300))
        await trigger(.resultsLoaded(await api.search(query)))
    }
    .cancellable(id: "search", cancelInFlight: true)

// Listen to a store for as long as the screen is open.
case .appeared:
    return .listen(to: noteStore.notes.values(), onEach: Action.notesChanged)
        .cancellable(id: "notes", cancelInFlight: true)

// Map stream elements that do not match an action's payload.
    return .listen(to: ticker.ticks(), onEach: { _ in .ticked })
        .cancellable(id: "timer", cancelInFlight: true)

// Stop a timer and leave, in one action.
case .quitTapped:
    return .merge(.cancel(id: "timer"), .navigate(to: .previousScreen))

// Fire and forget: the work matters, its result does not come back to this screen.
case .syncTapped:
    let notes = state.notes
    return .run { [syncStore] _ in await syncStore.sync(notes) }
        .cancellable(id: "sync", cancelInFlight: true)
```

Commands that run at the same time (a `.listen` and a `.run`, or the parts of a `.merge`) send
their actions in whatever order they finish. Never write code or tests that depend on that order.

A screen that must listen and load when it appears does both from the view, as two actions:

```swift
.onLoad {
    model.trigger(.appeared)            // starts .listen
    model.trigger(.refreshRequested)    // starts the load
}
.refreshable { await model.triggerAndWait(.refreshRequested) }
```

---

## 6. Dependencies and stores

### 6.1 A dependency

A dependency is a `Sendable` type that conforms to `DependencyKey`. Make its operations closures,
so tests and previews can replace them:

```swift
nonisolated struct Note: Identifiable, Equatable, Sendable {
    let id: Int
    var text: String
}

nonisolated struct NotesAPI: DependencyKey {
    var fetchNotes: @Sendable () async throws -> [Note]
    var save: @Sendable (_ id: Int, _ text: String) async throws -> Void

    static let liveValue = NotesAPI.live(server: .production)   // section 7
    static let testValue = NotesAPI(fetchNotes: { [] }, save: { _, _ in })
    static let previewValue = NotesAPI(
        fetchNotes: { [Note(id: 1, text: "Buy milk")] },
        save: { _, _ in try await Task.sleep(for: .seconds(1)) }
    )
}
```

- Read it in an updater: `@Dependency(NotesAPI.self) var api`.
- `liveValue` runs in the app, `testValue` in tests, `previewValue` (defaults to `testValue`) in
  Xcode Previews. Previews and tests never reach live services.
- Dependencies are `static let`: one instance shared by every screen. Per-screen data goes in
  `State`; per-screen resources (a player, a connection) are created by a dependency inside a
  cancellable command and stopped when it is cancelled.
- Replace for one view model: `ViewModel(of: MyScreen(), withDependencies: { $0[NotesAPI.self] = … })`.
- Time, randomness and IDs that tests must control are dependencies too (a `Ticker` with
  `ticks: @Sendable () -> AsyncStream<Void>`, an ID generator).

### 6.2 A store

Use a store when several screens show or change the same data, or when something must react to
events. A store is a `final class` dependency that holds `Shared` values and/or a `Broadcast`, and
has methods for the domain logic:

```swift
final class NoteStore: DependencyKey {
    let notes = Shared<[Note]>([])             // a value: the notes, now
    let events = Broadcast<NoteEvent>()         // things that happen
    private let api: NotesAPI

    init(api: NotesAPI) {
        self.api = api
    }

    func load() async throws {
        let notes = try await api.fetchNotes()
        self.notes.update { $0 = notes }        // every listening screen is told
    }

    func save(id: Int, text: String) async throws {
        try await api.save(id, text)
        notes.update { notes in
            if let index = notes.firstIndex(where: { $0.id == id }) { notes[index].text = text }
        }
        events.send(.saved(id: id))
    }

    static let liveValue = NoteStore(api: .liveValue)
    static let testValue = NoteStore(api: .testValue)
}

nonisolated enum NoteEvent: Equatable, Sendable {
    case saved(id: Int)
}
```

| | `Shared<Value>` | `Broadcast<Event>` |
|---|---|---|
| For | values that *are*: the notes | things that *happen*: a sync failed |
| Read now | `store.notes.value` | not possible |
| Change / send | `store.notes.update { $0.append(note) }` | `store.events.send(.saved(id: 1))` |
| A new listener first gets | the value now | nothing, only what is sent afterwards |
| A slow listener | skips to the newest value | gets every event, in order |

- Screens listen with `.listen(to: store.notes.values(), onEach: Action.notesChanged)`.
- Screens never write to each other: one screen calls the store, every listening screen updates.
- A store calls APIs; an API never calls a store.
- Inside `update(_:with:)`, synchronous store calls are fine (`store.notes.value`,
  `store.draft.update { … }`); async ones go in a command.
- Never read or update the same `Shared` inside its own `update { }` closure: it crashes.
- A store that throws must not report cancellation as a failure:
  `catch is CancellationError { return }` before the general `catch`.

### 6.3 A scoped store for one flow

Data that belongs to one multi-screen flow (a draft being created in a sheet) lives in a store the
flow gets when it is presented, and that is freed when it closes:

```swift
final class NoteDraftStore: DependencyKey {
    let draft = Shared(NoteDraft())
    static let liveValue = NoteDraftStore()
    static let testValue = NoteDraftStore()
}

// In AppView, when a screen asks for the flow:
router.present(.newNote, withDependencies: { $0[NoteDraftStore.self] = NoteDraftStore() })
```

Every screen built for that sheet by `RouterStack`, including screens pushed inside it, gets the
same fresh `NoteDraftStore`. Screens outside the sheet never see it. A view model created anywhere
else, such as in a view's `body`, gets the global `liveValue` instead.

---

## 7. Data layer

The data layer reaches the outside world, such as a server, files or a database, and gives the
rest of the app domain models. It has four parts, all `nonisolated` in a main-actor-by-default
app:

| Part | Does | Never |
|---|---|---|
| **API client** (`NotesAPI`) | One per area of data. Fetches, saves and deletes, maps DTOs to models, translates errors. May cache simply (a fixed expiry, cleared on its own writes) | calls a store, sends events, holds business rules, combines other API clients |
| **DTO** (`NoteDTO`) | The server's JSON, as the server sends it: its names, strings for dates and enums, optionals where the server may leave a field out | leaves the data layer |
| **Mapper** (`NoteMapper`) | Turns DTOs into domain models and back; throws when the data makes no sense | sends requests |
| **`Server`** | Builds requests for the app's backend, sends them, checks status codes, decodes JSON | knows any domain model |

The example app does all of this, with tests: `Server` in its
[`Networking`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/Networking) package, and the quiz API client, DTOs and mapper in
[`QuizKitImplementation/Data`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/QuizKitImplementation/Sources/QuizKitImplementation/Data).

No server yet? Write the whole data layer anyway, and give `Server` a `send` that answers in JSON,
from a separate package such as the example's [`PretendBackend`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/PretendBackend). It shares
no types with the app, so when the real server arrives, only `send` and that package go.

Name API clients after the data (`NotesAPI.fetchNotes`), never after endpoints
(`getNotesV2List`). A DTO belongs to one source: a second server gets its own DTOs.

### 7.1 API client

```swift
nonisolated enum NotesAPIError: Error {
    case invalidData
}

extension NotesAPI {
    /// Notes on the app's server.
    static func live(server: Server) -> NotesAPI {
        NotesAPI(
            fetchNotes: {
                let dtos: [NoteDTO] = try await server.get("/notes")
                return try dtos.map(NoteMapper.note)
            },
            save: { id, text in
                try await server.put("/notes/\(id)", body: NoteMapper.dto(id: id, text: text))
            }
        )
    }
}
```

The `NotesAPI` type, with its `testValue` and `previewValue`, is the one in section 6.1. Stores
and updaters only ever call its closures.

### 7.2 Server

One per backend, written once for the app. In a multi-module app it is its own `Networking`
module, with `public` types and a `public init` (section 11.1):

```swift
import Foundation

nonisolated enum ServerError: Error {
    case offline
    case invalidResponse
    case status(Int)
}

/// The app's backend: builds requests, sends them, checks the answer and decodes it.
nonisolated struct Server: Sendable {
    let host: String
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await URLSession.shared.data(for: $0)
    }

    static let production = Server(host: "api.example.com")

    func get<Response: Decodable>(_ path: String) async throws -> Response {
        try JSONDecoder().decode(Response.self, from: try await data(for: request(path, method: "GET")))
    }

    func put(_ path: String, body: some Encodable) async throws {
        var request = try request(path, method: "PUT")
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await data(for: request)
    }

    private func request(_ path: String, method: String) throws -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        guard let url = components.url else {
            throw ServerError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        return request
    }

    private func data(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw ServerError.offline
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw ServerError.invalidResponse
        }
        guard (200..<300).contains(status) else {
            throw ServerError.status(status)
        }
        return data
    }
}
```

Credentials, headers every request needs, and the decoder's settings go here, once. A second
backend is a second `Server`.

### 7.3 DTOs and mappers

```swift
/// A note as the server sends it.
nonisolated struct NoteDTO: Codable, Sendable {
    let id: String        // the server sends IDs as strings
    let body: String?     // and leaves out empty notes' text
}

/// Converts between the server's notes and the app's.
nonisolated enum NoteMapper {
    static func note(from dto: NoteDTO) throws -> Note {
        guard let id = Int(dto.id) else {
            throw NotesAPIError.invalidData
        }
        return Note(id: id, text: dto.body ?? "")
    }

    static func dto(id: Int, text: String) -> NoteDTO {
        NoteDTO(id: String(id), body: text)
    }
}
```

- The mapper does the conversions: `String` to `Int`, `nil` to a default, date strings to `Date`,
  strings to enums. The domain model stays the way the app wants it.
- When one bad item should not lose the rest, skip it: `dtos.compactMap { try? NoteMapper.note(from: $0) }`.
- Errors: the `Server` throws `ServerError`, mappers throw the API client's own error
  (`NotesAPIError`). A store may wrap them in its own; the updater turns them into a message.

### 7.4 Testing the data layer

- **Mappers:** decode sample JSON, the way the server sends it, then map:

  ```swift
  @Test func notesAreMappedFromTheServersJSON() throws {
      let json = Data(#"[{"id": "7", "body": "Milk"}, {"id": "8"}]"#.utf8)
      let dtos = try JSONDecoder().decode([NoteDTO].self, from: json)

      #expect(try dtos.map(NoteMapper.note) == [Note(id: 7, text: "Milk"), Note(id: 8, text: "")])
  }
  ```

- **API clients:** give `Server` a `send` that returns a canned answer, then call the API client:

  ```swift
  @Test func fetchingDecodesAndMapsTheServersNotes() async throws {
      let server = Server(host: "test", send: { _ in
          let response = try #require(
              HTTPURLResponse(url: URL(filePath: "/"), statusCode: 200, httpVersion: nil, headerFields: nil)
          )
          return (Data(#"[{"id": "7", "body": "Milk"}]"#.utf8), response)
      })

      #expect(try await NotesAPI.live(server: server).fetchNotes() == [Note(id: 7, text: "Milk")])
  }
  ```
- **Stores and updaters** never need the data layer: they get `NotesAPI(fetchNotes: { … })` with
  domain models, as in section 6.

---

## 8. Navigation

### 8.1 The pieces

- Each screen declares where it can go, as its own `NavigationAction`, and asks with
  `.navigate(to:)`.
- The app has one `enum AppRoute: Hashable` with every destination, and one root view that owns a
  `Router<AppRoute>` and a `RouterStack`. It is the only code that knows every screen.
- The root view passes each view model an `onNavigation` handler that turns the screen's
  `NavigationAction` into router calls. The trailing closure of `ViewModel(of:)` is that handler.

### 8.2 Template

```swift
enum AppRoute: Hashable {
    case note(id: Note.ID)
    case newNote
}

@main
struct NotesApp: App {
    var body: some Scene {
        WindowGroup { AppView() }
    }
}

struct AppView: View {
    @State private var router = Router<AppRoute>()

    var body: some View {
        RouterStack(router) {
            NoteListView(model: ViewModel(of: NoteList()) { navigationAction in
                switch navigationAction {
                case .note(let id): router.push(.note(id: id))
                case .newNote: router.present(.newNote, withDependencies: {
                    $0[NoteDraftStore.self] = NoteDraftStore()
                })
                }
            })
        } destination: { route, router in       // use THIS router: the one of the stack shown
            switch route {
            case .note(let id):
                NoteEditorView(model: ViewModel(of: NoteEditor(), initialState: .init(noteID: id)) { navigationAction in
                    switch navigationAction {
                    case .previousScreen: router.back()
                    }
                })
            case .newNote:
                NewNoteView(model: ViewModel(of: NewNote()) { navigationAction in
                    switch navigationAction {
                    case .noteList: router.dismiss()
                    }
                })
            }
        }
    }
}
```

### 8.3 Router calls

| Call | Does |
|---|---|
| `router.push(.route)` | shows a screen on top, in this stack |
| `router.pop()` | goes back one screen (nothing on the root) |
| `router.popToRoot()` | back to the first screen |
| `router.present(.route)` / `present(.route, as: .fullScreenCover)` | shows a sheet / full-screen cover with its own stack and router |
| `router.present(.route, withDependencies: { … })` | the same, with scoped dependencies |
| `router.dismiss()` | closes the sheet this router runs in |
| `router.back()` | pops, or closes the sheet on its first screen: use it for `.previousScreen` |
| `router.pop(); router.push(.next)` | replaces the top screen (a finished quiz with its results) |
| `router.path = [.route]` | starts the stack over |

- Inside `destination`, always use the `router` parameter, not the root router: in a sheet it is
  the sheet's router, so pushes stay in the sheet and `back()` closes it.
- Present one thing at a time: dismiss before presenting something else.
- Hide the back button while a screen saves (`.navigationBarBackButtonHidden(model.isSaving)`), so
  the user cannot leave before the result arrives.

---

## 9. Components with their own view model

A part of a screen with its own logic (a banner, a player) can have its own updater and view
model, created in the parent view's `body`:

```swift
.safeAreaInset(edge: .bottom) {
    SyncBannerView(model: ViewModel(of: SyncBanner()))   // @State inside SyncBannerView keeps it
}
```

Allowed only when the component uses global dependencies. A component that needs a scoped store
must be a screen the router builds.

---

## 10. Previews

Previews run the real updater. In Xcode Previews every dependency uses its `previewValue`
automatically; nothing to wire:

```swift
#Preview {
    NavigationStack {
        NoteListView(model: ViewModel(of: NoteList()))
    }
}
```

- Navigation is ignored in previews when you leave out `onNavigation`.
- To preview a specific situation, pass `initialState:` or replace one dependency with
  `withDependencies:`.
- To preview the whole app flow, preview `AppView()`.

---

## 11. Modules (multi-module apps)

Use this section when the app is split into feature modules. A single-module app skips it.

### 11.1 Layout

Every module is its own local Swift package: `Modules/Gear/Package.swift` (contracts) and
`Modules/GearImplementation/Package.swift` (implementation, with the test target). A package's
dependencies are the modules it may import: another feature's implementation depends on
`.package(path: "../Gear")`, never on `../GearImplementation`:

| Module | Holds | Imports | Imported by |
|---|---|---|---|
| `Gear` (contracts) | `GearRoute`, `GearExit`, `DependencyInterface`s other features use | nothing, or BuildUI for a `DependencyInterface` | anything |
| `GearImplementation` | `GearFeature`, screens, stores, `liveValue`s | `Gear`, shared modules, other contracts | **the app only** |
| `QuizKit`-style shared module | models and stores every feature uses | BuildUI | anything |
| `Networking` | `Server`, public, knowing no feature's types | nothing | implementations only |
| App target | `AppRoute`, `AppView` | every implementation | nothing |

Compile every module like the app: in each `Package.swift`, give each target
`swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("NonisolatedNonsendingByDefault"), .enableUpcomingFeature("InferIsolatedConformances")]`.

### 11.2 Contracts

```swift
// Gear
public enum GearRoute: Hashable, Sendable {      // where the feature opens, and its screens
    case list
    case details(gearID: Int)                     // IDs and display data only
}

public enum GearExit: Equatable, Sendable {      // where it leads outside itself; omit if nowhere
    case userProfile(userID: Int)
}

public struct GearClient: DependencyInterface {  // only if another module uses it
    public var gearCount: @Sendable (_ userID: Int) async throws -> Int
    public init(gearCount: @escaping @Sendable (_ userID: Int) async throws -> Int) {
        self.gearCount = gearCount
    }
    public static let testValue = GearClient(gearCount: { _ in 0 })
}
```

### 11.3 Implementation: the entry point

```swift
// GearImplementation
public struct GearFeature: Feature {
    public init() {}

    public func view(for route: GearRoute, router: FeatureRouter<GearRoute, GearExit>) -> some View {
        switch route {
        case .list:
            GearListView(model: ViewModel(of: GearList()) { navigationAction in
                switch navigationAction {
                case .details(let id): router.push(.details(gearID: id))
                case .owner(let id): router.exit(.userProfile(userID: id))
                }
            })
        case .details(let id):
            GearDetailsView(model: ViewModel(of: GearDetails(), initialState: .init(gearID: id)) { navigationAction in
                switch navigationAction {
                case .previousScreen: router.back()
                }
            })
        }
    }
}

extension GearClient: @retroactive DependencyKey {   // section 7 for the live value
    public static let liveValue = GearClient(gearCount: { _ in /* call the server */ 3 })
}

#Preview {
    FeatureStack(GearFeature(), root: .list)
}
```

- `view(for:router:)` is the feature's `AppView`: it creates every screen's view model and maps
  every `NavigationAction` to `router` calls. Screens stay `internal`.
- A feature without exits declares no `Exit` and takes `FeatureRouter<GearRoute, Never>`.
- A flow that needs a scoped store offers a public static function the app passes to `present`:
  `public static func newDraft(_ dependencies: inout DependencyValues) { dependencies[DraftStore.self] = DraftStore() }`.
- `FeatureRouter` has no `path`: replace a screen with `router.pop(); router.push(.next)`.
- Write `@retroactive DependencyKey` when the contracts are in another package, as in 11.1:
  without it Swift warns. Leave it out when both modules are in one package: there it is an error.

### 11.4 The app

```swift
enum AppRoute: Hashable {
    case gear(GearRoute)
    case profile(ProfileRoute)
}

struct AppView: View {
    @State private var router = Router<AppRoute>()

    var body: some View {
        RouterStack(router) {
            screen(for: .gear(.list), router: router)
        } destination: { route, router in
            screen(for: route, router: router)
        }
    }

    @ViewBuilder
    private func screen(for route: AppRoute, router: Router<AppRoute>) -> some View {
        switch route {
        case .gear(let route):
            GearFeature().view(for: route, router: router.scope(AppRoute.gear) { exit in
                switch exit {
                case .userProfile(let id): router.push(.profile(.details(userID: id)))
                }
            })
        case .profile(let route):
            ProfileFeature().view(for: route, router: router.scope(AppRoute.profile))
        }
    }
}
```

The app imports every implementation module, including those it only links for live values
(`import QuizKitImplementation`).

### 11.5 Rules

1. **Never import another feature's implementation module.** Import its contracts.
2. **Routes and exits never carry dependencies, closures or whole models.** IDs only; the
   destination reads models from a store.
3. **A feature never knows `AppRoute`.** It leaves with `router.exit(…)`; the app decides where.
4. **Keep contracts minimal.** Only what another module uses. Screens, updaters, stores used by
   one feature: `internal`.
5. **Shared stores are `DependencyInterface`s** in a shared module, with `liveValue` in its
   implementation module, so features never link the networking code. The data layer (API
   clients' live values, DTOs, mappers) lives in implementation modules; `Server` lives in its own
   `Networking` module; contracts and shared modules hold domain models only.
6. **Test each implementation in its own test target**, with `@testable import GearImplementation`.
   A test that checks only `Router`/`FeatureRouter` behaviour tests BuildUI, not the feature: test
   the updaters, and that every route builds:

   ```swift
   @Test func everyRouteHasAScreen() {
       let router = Router<HostRoute>().scope(HostRoute.gear) { (_: GearExit) in }
       _ = GearFeature().view(for: .list, router: router)
       _ = GearFeature().view(for: .details(gearID: 1), router: router)
   }
   ```

---

## 12. Tests

Use Swift Testing and `BuildUITesting`. Every test is `@MainActor`.

### 12.1 Template

```swift
import BuildUI
import BuildUITesting
import Testing
@testable import NotesApp

@MainActor
struct NoteEditorTests {
    @Test func savingGoesBack() async {
        let store = NoteStore(api: NotesAPI(fetchNotes: { [] }, save: { _, _ in }))
        let model = TestViewModel(of: NoteEditor(), initialState: .init(noteID: 1)) {
            $0[NoteStore.self] = store                 // trailing closure: dependencies
        }

        await model.trigger(.textChanged("Milk")) { $0.text = "Milk" }   // describe every change
        await model.trigger(.saveTapped) { $0.isSaving = true }
        await model.receive(.saved) { $0.isSaving = false }              // every action a command sends
        model.receiveNavigation(to: .previousScreen)                     // every navigation
        await model.finish()                                             // nothing left over
    }

    @Test func aFailedSaveShowsAnError() async {
        struct Offline: Error {}
        let store = NoteStore(api: NotesAPI(fetchNotes: { [] }, save: { _, _ in throw Offline() }))
        let model = TestViewModel(of: NoteEditor(), initialState: .init(noteID: 1)) {
            $0[NoteStore.self] = store
        }

        await model.trigger(.saveTapped) { $0.isSaving = true }
        await model.receive(.saveFailed("Could not save.")) {
            $0.isSaving = false
            $0.errorMessage = "Could not save."
        }
        await model.finish()
    }
}
```

### 12.2 Rules for tests

- `TestViewModel(of:)`'s trailing closure **replaces dependencies** (with `ViewModel(of:)` it is
  the navigation handler). Replace every dependency the updater uses; one that is not replaced
  fails the test and runs its `testValue`.
- A dependency captured in `.run { [api] … }` is read when `update` runs, so replace it even when
  the test never reaches the command.
- The closure after `trigger` / `receive` describes the change from the previous state: set only
  what changed. Leave it out when nothing changes.
- `receive` checks actions in the order they arrive. Commands running at the same time arrive in
  any order: test them in separate tests.
- A screen that listens (`.listen`) never finishes by itself: call `model.close()` (the user
  leaving) before `await model.finish()`.
- Control time with dependencies: give the updater a `Ticker` whose stream the test yields to,
  never real sleeps.
- Test stores directly too: call their methods, read `store.x.value`, or iterate
  `store.events.values()`.
- For a store a screen listens to, first receive its current value:
  `await model.receive(.notesChanged([]))`.

---

## 13. Decision guide

| You need | Use |
|---|---|
| Talk to a server | an API client built on `Server`, with DTOs and a mapper (section 7) |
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
| Split the app into feature modules | contracts + implementation per feature, `Feature`, `router.scope` (section 11) |
| A dependency used by other modules | `DependencyInterface` in contracts, `extension X: DependencyKey` in the implementation |
| Run one feature alone | `FeatureStack(MyFeature(), root: .first)` in a preview or sandbox app |

---

## 14. Compiler errors and their fixes

| Error | Fix |
|---|---|
| `main actor-isolated property 'api' cannot be accessed from outside of the actor` inside `.run` | capture it: `.run { [api] trigger in … }` |
| `main actor-isolated default value in a nonisolated context` on `static let liveValue` | mark the type it is built from `nonisolated` |
| `type 'X' does not conform to protocol 'Updater'` | make `update` exactly `func update(_ state: inout State, with action: Action) -> Command<Self>` |
| `mutable capture of 'inout' parameter 'state' is not allowed in concurrently-executing code` | copy what you need into a `let` before the command |
| `member 'titleChanged' expects argument of type 'String'` in `binding(_:onChange:)` | write `MyScreen.Action.titleChanged` |
| `instance method 'receive(_:timeout:sourceLocation:_:)' requires that 'X.Action' conform to 'Equatable'` | make `Action` (or `NavigationAction` for `receiveNavigation`) `Equatable` |
| `type 'Never' has no member 'previousScreen'` on `.navigate(to:)` | declare `enum NavigationAction` in the updater |
| `invalid conversion from throwing function … to non-throwing function type` on `.run` | handle errors inside: `do { … } catch { await trigger(.failed(…)) }`, or `try?` |
| `cannot infer type of closure parameter '_' without a type annotation` on `router.scope(…) { _ in }` | name the exit type: `{ (_: GearExit) in }` |
| `X has no live value.` when the app runs | the implementation module's `extension X: DependencyKey` is missing, or the app does not link that module |
| `main actor-isolated initializer … has different actor isolation` in an XCTest UI test target | set `SWIFT_DEFAULT_ACTOR_ISOLATION` to `nonisolated` for that target |

---

## 15. Before you finish

Check every item:

- [ ] Every view holds its view model as `@State var model: ViewModelOf<…>`.
- [ ] No state changes outside `update`; no `await` or `Task` in `update`.
- [ ] Every `.run` captures its dependencies and uses copies of state.
- [ ] Every listening command is `.listen` + `.cancellable(id:, cancelInFlight: true)`, started from `.onLoad`.
- [ ] Every `NavigationAction` case is a destination; screens never touch the router.
- [ ] `AppView` maps every `NavigationAction` to a router call, using `destination`'s `router`.
- [ ] Every dependency has `liveValue` and `testValue`; types it is built from are `nonisolated`.
- [ ] Data used by more than one screen lives in a store, not passed between screens.
- [ ] DTOs stay in the data layer; API clients never call stores; models hold no formatting.
- [ ] Saves and uploads use `.keepsRunningAfterClose()`, and the screen cannot be left mid-save.
- [ ] Every updater has `TestViewModel` tests that end with `finish()` (after `close()` when it listens).
- [ ] With modules: no module imports another feature's implementation; routes carry only IDs.
- [ ] The code follows CODING_STANDARDS.md, including its own checklist.
- [ ] The app builds with no warnings and the tests pass.

---

## 16. API reference

```swift
// Updater
protocol Updater {                              // @MainActor
    associatedtype State
    associatedtype Action
    associatedtype NavigationAction = Never
    func update(_ state: inout State, with action: Action) -> Command<Self>
}
typealias DefaultStateEquatable = Equatable & DefaultInitializable   // State with init()

// Command<U>
static var none: Self
static func run(_ operation: @escaping @Sendable (Trigger<U.Action>) async -> Void) -> Self
static func listen<Element: Sendable>(
    to stream: AsyncStream<Element>,
    onEach action: @escaping @Sendable (Element) -> U.Action
) -> Self
static func merge(_ commands: Self...) -> Self
static func cancel(id: some Hashable) -> Self
static func navigate(to navigationAction: U.NavigationAction) -> Self
func cancellable(id: some Hashable, cancelInFlight: Bool = false) -> Self
func keepsRunningAfterClose() -> Self
// Trigger<Action>: await trigger(.action)

// ViewModel<U> (typealias ViewModelOf<U>)
init(
    of: U,
    initialState: U.State,
    onNavigation: ((U.NavigationAction) -> Void)? = nil,
    withDependencies: (inout DependencyValues) -> Void = { _ in }
)
init(of: U, onNavigation: …, withDependencies: …)                       // when State: DefaultInitializable
var state: U.State                                                       // also model.someField
func trigger(_ action: U.Action)
func triggerAndWait(_ action: U.Action) async
func binding<Value>(_ keyPath: KeyPath<U.State, Value>, onChange: @escaping (Value) -> U.Action) -> Binding<Value>
func binding<Value>(_ keyPath: KeyPath<U.State, Value>, onChange: U.Action) -> Binding<Value>

// View
func onLoad(perform action: @escaping () -> Void) -> some View

// Router<Route: Hashable>
init(path: [Route] = [])
var path: [Route]
func push(_ route: Route); func pop(); func popToRoot()
func present(
    _ route: Route,
    as style: PresentationStyle = .sheet,
    withDependencies: (inout DependencyValues) -> Void = { _ in }
)
func dismiss(); func back()
// RouterStack(router) { root } destination: { route, router in … }

// Dependencies
protocol DependencyInterface: Sendable {      // declare in a contracts module when others use it
    static var testValue: Self { get }
    static var previewValue: Self { get }       // = testValue unless given
}
protocol DependencyKey: DependencyInterface {   // the usual dependency: all three values
    static var liveValue: Self { get }
}
@Dependency(Client.self) var client
// DependencyValues: $0[Client.self] = value

// Stores
final class Shared<Value: Sendable> { init(_:); var value: Value; func update(_:); func values() -> AsyncStream<Value> }
final class Broadcast<Event: Sendable> { init(); func send(_:); func values() -> AsyncStream<Event> }

// Modules
protocol Feature {                              // @MainActor
    associatedtype Route                        // make it Hashable, Sendable
    associatedtype Exit = Never
    func view(for route: Route, router: FeatureRouter<Route, Exit>) -> some View
}
// FeatureRouter<Route, Exit>
func push(_:); func pop(); func dismiss(); func back(); func exit(_ exit: Exit)
func present(_ route: Route, as style: PresentationStyle = .sheet, withDependencies: … = { _ in })
// Router
func scope<R, Exit>(_ embed: (R) -> Route, onExit: (Exit) -> Void) -> FeatureRouter<R, Exit>
func scope<R>(_ embed: (R) -> Route) -> FeatureRouter<R, Never>
// FeatureStack(feature, root:, path: [] , onExit: = { _ in }, withDependencies: = { _ in })

// BuildUITesting: TestViewModel<U> (State: Equatable)
init(of: U, initialState: U.State, withDependencies: …)                  // trailing closure = dependencies
init(of: U, withDependencies: …)                                         // when State: DefaultInitializable
var state: U.State
func trigger(_ action: U.Action, _ expectedChange: ((inout U.State) -> Void)? = nil) async
func receive(_ action: U.Action, timeout: Duration = .seconds(1), _ expectedChange: …) async
func receiveNavigation(to: U.NavigationAction)
func close()
func finish(timeout: Duration = .seconds(1)) async
```
