# BuildUI: Navigation

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

## The pieces

- Each screen declares where it can go, as its own `NavigationAction`, and asks with
  `.navigate(to:)`.
- The app has one `enum AppRoute: Hashable` with every destination, and one root view that owns a
  `Router<AppRoute>` and a `RouterStack`. It is the only code that knows every screen.
- The root view passes each view model an `onNavigation` handler that turns the screen's
  `NavigationAction` into router calls. The trailing closure of `ViewModel(of:)` is that handler.

## Template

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

## Router calls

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
- While a screen saves, stop the user leaving before the result arrives: hide the back button,
  `.navigationBarBackButtonHidden(model.isSaving)`, and in a sheet stop the swipe down too,
  `.interactiveDismissDisabled(model.isSaving)`.
- A deep link (`Router(path: […])` built from a URL) comes from outside the app: build routes only
  from values you have checked, and make every screen cope with an ID that does not exist, as
  going back when a quiz is not found.
