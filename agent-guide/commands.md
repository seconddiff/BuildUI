# BuildUI: Commands

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

Every `update` returns one `Command<Self>`:

| Command | Use it for |
|---|---|
| `.none` | nothing to do |
| `.run { [deps] trigger in … }` | async work; send results with `await trigger(.action)` |
| `.listen(to: stream, onEach: Action.case)` | an action for every value of an `AsyncStream`, for as long as it runs |
| `.navigate(to: .destination)` | ask to go somewhere ([navigation](navigation.md)) |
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

## Recipes

```swift
// Load once.
case .appeared:
    state.isLoading = true
    return .run { [api] trigger in
        do {
            await trigger(.loaded(try await api.fetchNotes()))
        } catch {
            await trigger(.loadFailed("Could not load."))
        }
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

// Fire and forget: the work matters, its result does not come back to this screen. It goes on
// when the user leaves, like a save.
case .syncTapped:
    let notes = state.notes
    return .run { [syncStore] _ in await syncStore.sync(notes) }
        .cancellable(id: "sync", cancelInFlight: true)
        .keepsRunningAfterClose()
```

A `do`/`catch` in a command needs no `catch is CancellationError`: once a command is cancelled,
`trigger` does nothing, so a cancelled load never shows "Could not load".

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

Listening that should stop while another screen covers this one, such as location updates, starts
from `.task` instead. SwiftUI cancels the task when a pushed screen covers this one, which cancels
the command, and starts it again when the screen comes back:

```swift
.task { await model.triggerAndWait(.becameVisible) }   // returns .listen(…).cancellable(…)
```
