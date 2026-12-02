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
        } destination: { route, _ in
            switch route {
            case .results(let quizID): Text("Results \(quizID)")
            case .settings: Text("Settings")
            }
        }
        _ = stack.body
    }

    // MARK: Sheets and full-screen covers

    @Test func presentShowsTheRouteInItsOwnStack() {
        let router = Router<AppRoute>()
        router.present(.settings)

        #expect(router.presented?.route == .settings)
        #expect(router.presented?.style == .sheet)
        #expect(router.presented?.router !== router)
        #expect(router.path.isEmpty)
    }

    @Test func pushInsideASheetStaysInTheSheet() {
        let router = Router<AppRoute>()
        router.present(.settings, as: .fullScreenCover)
        let sheetRouter = router.presented!.router

        sheetRouter.push(.results(quizID: 7))

        #expect(sheetRouter.path == [.results(quizID: 7)])
        #expect(router.path.isEmpty)
    }

    @Test func dismissClosesTheSheetItRunsIn() {
        let router = Router<AppRoute>()
        router.present(.settings)

        router.presented!.router.dismiss()

        #expect(router.presented == nil)
    }

    @Test func dismissOnTheRootRouterDoesNothing() {
        let router = Router<AppRoute>(path: [.settings])
        router.dismiss()
        #expect(router.path == [.settings])
    }

    @Test func backPopsFirstThenClosesTheSheet() {
        let router = Router<AppRoute>()
        router.present(.settings)
        let sheetRouter = router.presented!.router
        sheetRouter.push(.results(quizID: 7))

        sheetRouter.back()
        #expect(sheetRouter.path.isEmpty)
        #expect(router.presented != nil)

        sheetRouter.back()
        #expect(router.presented == nil)
    }

    @Test func aSheetCanPresentAnotherSheet() {
        let router = Router<AppRoute>()
        router.present(.settings)
        let sheetRouter = router.presented!.router

        sheetRouter.present(.results(quizID: 7))
        sheetRouter.presented!.router.back()

        #expect(sheetRouter.presented == nil)
        #expect(router.presented != nil)
    }

    @Test func theSameScreenWorksPushedOrPresented() {
        // `previousScreen` mapped to `back()` closes a sheet, or pops a pushed screen.
        func quiz(_ router: Router<AppRoute>) -> ViewStateProviderOf<Quiz> {
            ViewStateProvider(of: Quiz()) { navigationAction in
                switch navigationAction {
                case .showResults(let quizID): router.push(.results(quizID: quizID))
                case .previousScreen: router.back()
                }
            }
        }

        let pushed = Router<AppRoute>(path: [.settings])
        quiz(pushed).trigger(.closeTapped)
        #expect(pushed.path.isEmpty)

        let root = Router<AppRoute>()
        root.present(.settings)
        quiz(root.presented!.router).trigger(.closeTapped)
        #expect(root.presented == nil)
    }
}
