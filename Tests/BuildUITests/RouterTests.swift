import SwiftUI
import Testing
import BuildUI

enum AppRoute: Hashable {
    case results(quizID: Int)
    case settings
}

@MainActor
struct RouterTests {
    @Test func pushAddsOnTop() {
        let router = Router<AppRoute>()
        router.push(.results(quizID: 7))
        router.push(.settings)
        #expect(router.path == [.results(quizID: 7), .settings])
    }

    @Test func popRemovesTheTopScreen() {
        let router = Router<AppRoute>(path: [.results(quizID: 7), .settings])
        router.pop()
        #expect(router.path == [.results(quizID: 7)])
    }

    @Test func popOnTheRootScreenDoesNothing() {
        let router = Router<AppRoute>()
        router.pop()
        #expect(router.path.isEmpty)
    }

    @Test func popToRootRemovesEverything() {
        let router = Router<AppRoute>(path: [.results(quizID: 7), .settings])
        router.popToRoot()
        #expect(router.path.isEmpty)
    }

    @Test func aScreenNavigatesThroughTheRouter() async {
        let router = Router<AppRoute>()
        let provider = ViewStateProvider(of: Quiz()) { navigationAction in
            switch navigationAction {
            case .showResults(let quizID): router.push(.results(quizID: quizID))
            case .previousScreen: router.pop()
            }
        }

        await provider.triggerAndWait(.saveTapped)
        #expect(router.path == [.results(quizID: 7)])

        provider.trigger(.closeTapped)
        #expect(router.path.isEmpty)
    }

    @Test func routerStackBuildsWithRealViews() {
        let router = Router<AppRoute>()
        let stack = RouterStack(router) {
            Text("Quiz")
        } destination: { route in
            switch route {
            case .results(let quizID): Text("Results \(quizID)")
            case .settings: Text("Settings")
            }
        }
        _ = stack.body
    }
}
