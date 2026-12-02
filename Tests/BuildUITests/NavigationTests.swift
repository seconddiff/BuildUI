import Testing
import BuildUI

/// A quiz that saves, then asks to show the results. It never knows what the results screen is.
struct Quiz: Updater {
    struct State: DefaultStateEquatable {
        var isSaving = false
    }

    enum Action: Equatable {
        case saveTapped
        case saved(quizID: Int)
        case closeTapped
    }

    enum NavigationAction: Equatable {
        case showResults(quizID: Int)
        case previousScreen
    }

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            state.isSaving = true
            return .run { trigger in
                await trigger(.saved(quizID: 7))
            }
        case .saved(let quizID):
            state.isSaving = false
            return .navigate(to: .showResults(quizID: quizID))
        case .closeTapped:
            return .navigate(to: .previousScreen)
        }
    }
}

/// Stands in for a router: records where the screen asked to go.
@MainActor
final class RecordingRouter {
    var navigationActions: [Quiz.NavigationAction] = []
}

@MainActor
struct NavigationTests {
    @Test func navigateIsHandedToTheHandlerStraightAway() {
        let router = RecordingRouter()
        let provider = ViewStateProvider(of: Quiz()) { router.navigationActions.append($0) }

        provider.trigger(.closeTapped)

        #expect(router.navigationActions == [.previousScreen])
    }

    @Test func navigationCanFollowAsyncWork() async {
        let router = RecordingRouter()
        let provider = ViewStateProvider(of: Quiz()) { router.navigationActions.append($0) }

        await provider.triggerAndWait(.saveTapped)

        #expect(router.navigationActions == [.showResults(quizID: 7)])
        #expect(provider.isSaving == false)
    }

    @Test func withoutAHandlerNavigationIsIgnored() {
        // Like a preview: the screen works, it just goes nowhere.
        let provider = ViewStateProvider(of: Quiz())
        provider.trigger(.closeTapped)
        #expect(provider.state == Quiz.State())
    }
}
