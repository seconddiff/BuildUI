import Testing
import BuildUI
import BuildUITesting

@MainActor
struct TestViewStateProviderTests {
    // MARK: Passing tests: how you would use it

    @Test func checksEachStateChange() async {
        let provider = TestViewStateProvider(of: Counter())
        await provider.trigger(.incrementTapped) { $0.count = 1 }
        await provider.trigger(.incrementTapped) { $0.count = 2 }
        await provider.trigger(.decrementTapped) { $0.count = 1 }
        await provider.finish()
    }

    @Test func receivesActionsFromCommands() async {
        let provider = TestViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
        await provider.trigger(.loadTapped) {
            $0.isLoading = true
        }
        await provider.receive(.numberLoaded(42)) {
            $0.isLoading = false
            $0.number = 42
        }
        await provider.finish()
    }

    @Test func receivesNavigation() async {
        let provider = TestViewStateProvider(of: Quiz())
        await provider.trigger(.saveTapped) {
            $0.isSaving = true
        }
        await provider.receive(.saved(quizID: 7)) {
            $0.isSaving = false
        }
        provider.receiveNavigation(to: .showResults(quizID: 7))
        await provider.finish()
    }

    @Test func cancelledCommandsNeverDeliver() async {
        let provider = TestViewStateProvider(of: Search())
        await provider.trigger(.queryChanged("a"))
        await provider.trigger(.queryChanged("ab"))   // cancels the "a" search
        await provider.receive(.resultsLoaded("ab")) {
            $0.results = ["ab"]
        }
        await provider.finish()   // fails if the "a" result had arrived
    }

    // MARK: Failing tests: it catches what the test did not expect

    @Test func catchesAWrongStateChange() async {
        let provider = TestViewStateProvider(of: Counter())
        await withKnownIssue {
            await provider.trigger(.incrementTapped) { $0.count = 2 }
        }
    }

    @Test func catchesAnUndescribedStateChange() async {
        let provider = TestViewStateProvider(of: Counter())
        await withKnownIssue {
            await provider.trigger(.incrementTapped)   // count changed, but the test did not say so
        }
    }

    @Test func catchesAWrongReceivedAction() async {
        let provider = TestViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
        await provider.trigger(.loadTapped) { $0.isLoading = true }
        await withKnownIssue {
            await provider.receive(.numberLoaded(1))
        }
    }

    @Test func catchesAnActionThatWasNeverReceived() async {
        let provider = TestViewStateProvider(of: NumberLoader(fetchNumber: { 42 }))
        await provider.trigger(.loadTapped) { $0.isLoading = true }
        await withKnownIssue {
            await provider.finish()
        }
    }

    @Test func catchesANavigationThatWasNeverReceived() async {
        let provider = TestViewStateProvider(of: Quiz())
        await provider.trigger(.closeTapped)
        await withKnownIssue {
            await provider.finish()
        }
    }

    @Test func catchesACommandThatNeverFinishes() async {
        let provider = TestViewStateProvider(of: LongWork(report: { _ in }))
        await provider.trigger(.startTapped)
        await withKnownIssue {
            await provider.finish(timeout: .milliseconds(50))
        }
    }
}
