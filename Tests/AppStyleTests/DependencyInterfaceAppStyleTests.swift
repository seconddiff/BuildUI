import BuildUI
import Testing

// In an Xcode 26 app module this class, and its `DependencyKey` conformance, are main-actor
// isolated, as `QuizStore` is in the example app.
final class LibraryStore: DependencyInterface {
    let name: String
    init(name: String) { self.name = name }
    static let testValue = LibraryStore(name: "test")
}

extension LibraryStore: DependencyKey {
    static let liveValue = LibraryStore(name: "live")
}

struct DependencyInterfaceAppStyleTests {
    @Test func theLiveValueIsFoundOnTheMainActor() {
        #expect(DependencyValues(context: .live)[LibraryStore.self].name == "live")
    }

    @Test func theLiveValueIsFoundOffTheMainActor() async {
        let name = await Task.detached { @Sendable in
            DependencyValues(context: .live)[LibraryStore.self].name
        }.value
        #expect(name == "live")
    }
}
