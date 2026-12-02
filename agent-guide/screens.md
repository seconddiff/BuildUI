# BuildUI: A screen

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

## Template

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

## State

- `State` holds everything the view shows, and nothing else. Derived values are computed
  properties on `State`.
- Make it `Equatable`: tests need it.
- When the screen can start empty, conform it to **`DefaultStateEquatable`** (`Equatable` and
  `init()`): then `initialState` can be left out, `ViewModel(of: MyScreen())`.
- When the screen needs input (an ID, a score), give `State` `let` properties and no defaults for
  them, and pass `initialState: .init(noteID: id)`.
- Pass IDs between screens, not whole models. The screen reads the model from a store.

## Actions

- `Action` should be `Equatable` (`TestViewModel.receive` requires it).
- User actions: `…Tapped`, `…Changed(value)`, `appeared`. Command results: `…Loaded(value)`,
  `saved`, `…Failed(message)`.
- Every `case` returns a `Command`, usually `.none`.

## The view

- Read state through the view model directly: `model.text`, not `model.state.text`.
- Send actions: `model.trigger(.saveTapped)`. In `.task` and `.refreshable`, use
  `await model.triggerAndWait(.refreshRequested)`, which waits for the command to finish.
- Run something once when the screen first appears: `.onLoad { model.trigger(.appeared) }`. Use
  `.onLoad`, not `.onAppear`, which runs again every time the user comes back to the screen.

## Bindings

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

## Components with their own view model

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

## Previews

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
