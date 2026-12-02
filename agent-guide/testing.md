# BuildUI: Tests

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

Use Swift Testing and `BuildUITesting`. Every test is `@MainActor`.

## Template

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

## Rules for tests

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
