import Testing
import BuildUI

/// Search-as-you-type: each keystroke starts a slow search.
struct Search: Updater {
    struct State: DefaultStateEquatable {
        var results: [String] = []
    }

    enum Action: Equatable {
        case queryChanged(String)
        case resultsLoaded(String)
    }

    var cancelInFlight = true

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .queryChanged(let query):
            return .run { trigger in
                try? await Task.sleep(for: .milliseconds(50))
                await trigger(.resultsLoaded(query))
            }
            .cancellable(id: "search", cancelInFlight: cancelInFlight)
        case .resultsLoaded(let query):
            state.results.append(query)
            return .none
        }
    }
}

/// Starts long work that can be stopped. Reports through `report` whether the work was
/// cancelled (`true`) or ran to the end (`false`).
struct LongWork: Updater {
    struct State: DefaultStateEquatable {
        var finished = false
    }

    enum Action: Equatable {
        case startTapped
        case stopTapped
        case finished
    }

    let report: @Sendable (Bool) -> Void

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .startTapped:
            return .run { trigger in
                do {
                    try await Task.sleep(for: .seconds(10))
                    report(false)
                    await trigger(.finished)
                } catch {
                    report(true)
                }
            }
            .cancellable(id: "work")
        case .stopTapped:
            return .cancel(id: "work")
        case .finished:
            state.finished = true
            return .none
        }
    }
}

/// Saves in the background, and must finish even if the screen closes. Reports through `report`
/// whether the save was cancelled (`true`) or finished (`false`).
struct Saver: Updater {
    struct State: DefaultStateEquatable {
        var saved = false
    }

    enum Action: Equatable {
        case saveTapped
        case saved
    }

    let report: @Sendable (Bool) -> Void

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .saveTapped:
            return .run { trigger in
                do {
                    try await Task.sleep(for: .milliseconds(50))   // the save
                    report(false)
                } catch {
                    report(true)
                }
                await trigger(.saved)
            }
            .keepsRunningAfterClose()
        case .saved:
            state.saved = true
            return .none
        }
    }
}

@MainActor
struct CancellationTests {
    @Test func cancelInFlightKeepsOnlyTheNewestResult() async {
        let provider = ViewStateProvider(of: Search())
        provider.trigger(.queryChanged("a"))
        await provider.triggerAndWait(.queryChanged("ab"))
        #expect(provider.results == ["ab"])
    }

    @Test func withoutCancelInFlightEveryResultArrives() async {
        let provider = ViewStateProvider(of: Search(cancelInFlight: false))
        // Both searches run at the same time, so wait for both and ignore their order.
        async let first: Void = provider.triggerAndWait(.queryChanged("a"))
        async let second: Void = provider.triggerAndWait(.queryChanged("ab"))
        _ = await (first, second)
        #expect(Set(provider.results) == ["a", "ab"])
    }

    @Test func cancelStopsTheCommandWithThatID() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        let provider = ViewStateProvider(of: LongWork(report: { report.yield($0) }))

        provider.trigger(.startTapped)
        provider.trigger(.stopTapped)

        var iterator = reports.makeAsyncIterator()
        let wasCancelled = await iterator.next()
        #expect(wasCancelled == true)
        #expect(provider.finished == false)
    }

    @Test func closingTheScreenCancelsItsCommands() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        var provider: ViewStateProviderOf<LongWork>? = ViewStateProvider(
            of: LongWork(report: { report.yield($0) })
        )

        provider?.trigger(.startTapped)
        provider = nil   // the screen closes and its provider is freed

        var iterator = reports.makeAsyncIterator()
        let wasCancelled = await iterator.next()
        #expect(wasCancelled == true)
    }

    @Test func keepsRunningAfterCloseFinishesWhenTheScreenCloses() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        var provider: ViewStateProviderOf<Saver>? = ViewStateProvider(
            of: Saver(report: { report.yield($0) })
        )

        provider?.trigger(.saveTapped)
        provider = nil   // the screen closes before the save is done

        var iterator = reports.makeAsyncIterator()
        let wasCancelled = await iterator.next()
        #expect(wasCancelled == false)
    }

    @Test func keepsRunningAfterCloseIgnoresACancelledCaller() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        let provider = ViewStateProvider(of: Saver(report: { report.yield($0) }))

        // Like a `.task { await provider.triggerAndWait(.saveTapped) }` whose view disappears.
        let caller = Task { await provider.triggerAndWait(.saveTapped) }
        caller.cancel()

        var iterator = reports.makeAsyncIterator()
        let wasCancelled = await iterator.next()
        #expect(wasCancelled == false)
        await caller.value
    }
}
