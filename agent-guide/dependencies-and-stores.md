# BuildUI: Dependencies and stores

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

## A dependency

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

    static let liveValue = NotesAPI.live(server: .production)   // data-layer.md
    static let testValue = NotesAPI(fetchNotes: { [] }, save: { _, _ in })
    static let previewValue = NotesAPI(
        fetchNotes: { [Note(id: 1, text: "Buy milk")] },
        save: { _, _ in try await Task.sleep(for: .seconds(1)) }
    )
}
```

- Read it in an updater: `@Dependency(NotesAPI.self) var api`.
- `liveValue` runs in the app, `testValue` in tests, `previewValue` (defaults to `testValue`) in
  Xcode Previews. Previews and tests never reach live services, and release builds always use
  `liveValue`: never put anything in `previewValue` that a shipped app must not do, but it would
  not happen anyway.
- Dependencies are `static let`: one instance shared by every screen. Per-screen data goes in
  `State`; per-screen resources (a player, a connection) are created by a dependency inside a
  cancellable command and stopped when it is cancelled.
- Replace for one view model: `ViewModel(of: MyScreen(), withDependencies: { $0[NotesAPI.self] = … })`.
- Time, randomness and IDs that tests must control are dependencies too (a `Ticker` with
  `ticks: @Sendable () -> AsyncStream<Void>`, an ID generator).

## A store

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
- A store that throws passes errors up, cancellation included. A store that reports failures
  itself, as an event or a status, must not report cancellation as one: put
  `catch let error as CancellationError { throw error }` before the general `catch`.

## A scoped store for one flow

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
