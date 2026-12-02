import BuildUI
import BuildUITesting
import Testing

@MainActor
struct TestViewModelTests {
    // MARK: - Passing tests: how you would use it

    @Test func checksEachStateChange() async {
        let model = TestViewModel(of: Counter())
        await model.trigger(.incrementTapped) { $0.count = 1 }
        await model.trigger(.incrementTapped) { $0.count = 2 }
        await model.trigger(.decrementTapped) { $0.count = 1 }
        await model.finish()
    }

    @Test func receivesActionsFromCommands() async {
        let model = TestViewModel(of: NumberLoader(fetchNumber: { 42 }))
        await model.trigger(.loadTapped) {
            $0.isLoading = true
        }
        await model.receive(.numberLoaded(42)) {
            $0.isLoading = false
            $0.number = 42
        }
        await model.finish()
    }

    @Test func receivesNavigation() async {
        let model = TestViewModel(of: Quiz())
        await model.trigger(.saveTapped) {
            $0.isSaving = true
        }
        await model.receive(.saved(quizID: 7)) {
            $0.isSaving = false
        }
        model.receiveNavigation(to: .showResults(quizID: 7))
        await model.finish()
    }

    @Test func cancelledCommandsNeverDeliver() async {
        let model = TestViewModel(of: Search())
        await model.trigger(.queryChanged("a"))
        await model.trigger(.queryChanged("ab"))   // cancels the "a" search
        await model.receive(.resultsLoaded("ab")) {
            $0.results = ["ab"]
        }
        await model.finish()   // fails if the "a" result had arrived
    }

    // MARK: - Failing tests: it catches what the test did not expect

    @Test func catchesAWrongStateChange() async {
        let model = TestViewModel(of: Counter())
        await withKnownIssue {
            await model.trigger(.incrementTapped) { $0.count = 2 }
        }
    }

    @Test func catchesAnUndescribedStateChange() async {
        let model = TestViewModel(of: Counter())
        await withKnownIssue {
            await model.trigger(.incrementTapped)   // count changed, but the test did not say so
        }
    }

    @Test func catchesAWrongReceivedAction() async {
        let model = TestViewModel(of: NumberLoader(fetchNumber: { 42 }))
        await model.trigger(.loadTapped) { $0.isLoading = true }
        await withKnownIssue {
            await model.receive(.numberLoaded(1))
        }
    }

    @Test func catchesAnActionThatWasNeverReceived() async {
        let model = TestViewModel(of: NumberLoader(fetchNumber: { 42 }))
        await model.trigger(.loadTapped) { $0.isLoading = true }
        await withKnownIssue {
            await model.finish()
        }
    }

    @Test func catchesANavigationThatWasNeverReceived() async {
        let model = TestViewModel(of: Quiz())
        await model.trigger(.closeTapped)
        await withKnownIssue {
            await model.finish()
        }
    }

    @Test func catchesACommandThatNeverFinishes() async {
        let model = TestViewModel(of: LongWork(report: { _ in }))
        await model.trigger(.startTapped)
        await withKnownIssue {
            await model.finish(timeout: .milliseconds(50))
        }
    }

    // MARK: - close()

    @Test func closeStopsASubscriptionSoTheTestCanFinish() async {
        let (messages, send) = AsyncStream<String>.makeStream()
        let model = TestViewModel(of: Inbox()) {
            $0[MessageClient.self] = MessageClient(messages: { messages })
        }

        await model.trigger(.appeared)
        send.yield("Hi")
        await model.receive(.messageReceived("Hi")) { $0.messages = ["Hi"] }

        model.close()
        send.yield("Too late")   // nobody is listening any more
        await model.finish()
    }

    @Test func closeLetsKeepsRunningAfterCloseCommandsFinish() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        let model = TestViewModel(of: Saver(report: { report.yield($0) }))

        await model.trigger(.saveTapped)
        model.close()   // the user leaves while saving
        await model.finish()

        var iterator = reports.makeAsyncIterator()
        #expect(await iterator.next() == false)   // the save finished, it was not cancelled
    }

    @Test func withoutCloseASubscriptionStillFailsFinish() async {
        let model = TestViewModel(of: Inbox()) {
            $0[MessageClient.self] = MessageClient(messages: { AsyncStream { _ in } })
        }
        await model.trigger(.appeared)
        await withKnownIssue {
            await model.finish(timeout: .milliseconds(50))
        }
    }
}
