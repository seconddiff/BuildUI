import BuildUI
import SwiftUI
import Testing

// In an Xcode 26 app these enums are main-actor isolated, and so is their `Hashable` conformance.
// `Feature` must still accept them as routes.
enum NotesRoute: Hashable {
    case list
    case note(id: Int)
}

enum NotesExit: Equatable {
    case settings
}

struct NotesFeature: Feature {
    func view(for route: NotesRoute, router: FeatureRouter<NotesRoute, NotesExit>) -> some View {
        switch route {
        case .list:
            Button("Note 1") { router.push(.note(id: 1)) }
            Button("Settings") { router.exit(.settings) }
        case .note(let id):
            Text("Note \(id)")
        }
    }
}

enum NotesAppRoute: Hashable {
    case notes(NotesRoute)
    case settings
}

struct FeatureAppStyleTests {
    @Test func aFeatureIsShownWithTheHostsRoutes() {
        let router = Router<NotesAppRoute>()
        var exits: [NotesExit] = []
        let notes = router.scope(NotesAppRoute.notes) { exits.append($0) }

        _ = NotesFeature().view(for: .list, router: notes)
        notes.push(.note(id: 1))
        notes.exit(.settings)

        #expect(router.path == [.notes(.note(id: 1))])
        #expect(exits == [.settings])
    }
}

struct FeatureStackAppStyleTests {
    @Test func aSandboxRunsTheFeature() {
        _ = FeatureStack(NotesFeature(), root: .list).body
        _ = FeatureStack(NotesFeature(), root: .list, path: [.note(id: 1)]) { exit in
            print(exit)
        }.body
    }
}

#Preview {
    FeatureStack(NotesFeature(), root: .list)
}
