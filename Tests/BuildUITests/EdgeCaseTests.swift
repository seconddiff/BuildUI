import BuildUI
import BuildUITesting
import os
import SwiftUI
import Testing

// Edge cases found in review: each test names the behaviour it protects.

/// An upload that keeps running after the screen closes, but can still be stopped on purpose.
struct Upload: Updater {
    struct State: DefaultStateEquatable {}

    enum Action: Equatable {
        case uploadTapped
        case stopTapped
    }

    let report: @Sendable (Bool) -> Void   // true: cancelled

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .uploadTapped:
            return .run { _ in
                do {
                    try await Task.sleep(for: .seconds(10))
                    report(false)
                } catch {
                    report(true)
                }
            }
            .keepsRunningAfterClose()
            .cancellable(id: "upload")
        case .stopTapped:
            return .cancel(id: "upload")
        }
    }
}

private struct PrivateClient {}

/// Uses a dependency in `update`, through a binding.
struct NameTag: Updater {
    struct State: DefaultStateEquatable {
        var name = ""
        var greeting = ""
    }

    enum Action: Equatable {
        case nameChanged(String)
    }

    @Dependency(Greeter.self) var greeter

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .nameChanged(let name):
            state.name = name
            return .run { trigger in
                _ = await greeter.greet(name)
            }
        }
    }
}

/// Reads an unreplaced dependency for every message.
struct GreetingInbox: Updater {
    struct State: DefaultStateEquatable {}

    enum Action: Equatable {
        case greet
    }

    @Dependency(IDGenerator.self) var ids

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        _ = ids.next()
        _ = ids.next()
        _ = ids.next()
        return .none
    }
}

@MainActor
struct EdgeCaseTests {
    // MARK: - Cancellation

    @Test func triggerAndWaitCancelsTheCommandWhenTheCallerIsCancelled() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        let model = ViewModel(of: LongWork(report: { report.yield($0) }))

        let caller = Task { await model.triggerAndWait(.startTapped) }
        // Lets the caller start the command, so this cancels running work. If it has not started
        // yet, it starts already cancelled and the test still holds.
        try? await Task.sleep(for: .milliseconds(20))
        caller.cancel()

        var iterator = reports.makeAsyncIterator()
        #expect(await iterator.next() == true)
    }

    @Test func cancelIDStopsACommandThatKeepsRunningAfterClose() async {
        let (reports, report) = AsyncStream<Bool>.makeStream()
        let model = ViewModel(of: Upload(report: { report.yield($0) }))

        model.trigger(.uploadTapped)
        model.trigger(.stopTapped)

        var iterator = reports.makeAsyncIterator()
        #expect(await iterator.next() == true)
    }

    // MARK: - Router

    @Test func aLateDismissFromAReplacedSheetDoesNothing() throws {
        let root = Router<AppRoute>()
        root.present(.settings)
        let oldSheet = try #require(root.presented).router
        oldSheet.dismiss()
        root.present(.results(quizID: 7))

        oldSheet.dismiss()   // e.g. a tap during the closing animation

        #expect(root.presented?.route == .results(quizID: 7))
    }

    @Test func routerStackBuildsItsRootWithTheRoutersDependencies() throws {
        let root = Router<GearRoute>()
        let scoped = GearDraftStore()
        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = scoped })
        let flow = try #require(root.presented).router

        var seen: GearDraftStore?
        _ = RouterStack(flow) {
            let _ = { seen = Dependency(GearDraftStore.self).wrappedValue }()
            Text("Name")
        } destination: { _, _ in
            Text("Next")
        }

        #expect(seen === scoped)
    }

    // MARK: - Stores

    @Test func aStoppedListenerIsRemoved() async {
        let shared = Shared(0)
        let events = Broadcast<Int>()
        let listening = Task {
            async let a: Void = { for await _ in shared.values() {} }()
            async let b: Void = { for await _ in events.values() {} }()
            _ = await (a, b)
        }
        await waitUntil { shared.listenerCount + events.listenerCount == 2 }
        #expect(shared.listenerCount == 1)
        #expect(events.listenerCount == 1)

        listening.cancel()
        await waitUntil { shared.listenerCount + events.listenerCount == 0 }
        #expect(shared.listenerCount == 0)
        #expect(events.listenerCount == 0)
    }

    @Test func everyListenerGetsEventsSentFromManyThreadsInTheSameOrder() async throws {
        let events = Broadcast<Int>()
        let first = events.values()
        let second = events.values()

        await withTaskGroup(of: Void.self) { group in
            for number in 0..<500 {
                group.addTask { events.send(number) }
            }
        }

        var firstOrder: [Int] = []
        var secondOrder: [Int] = []
        var firstIterator = first.makeAsyncIterator()
        var secondIterator = second.makeAsyncIterator()
        for _ in 0..<500 {
            firstOrder.append(try #require(await firstIterator.next()))
            secondOrder.append(try #require(await secondIterator.next()))
        }
        #expect(firstOrder == secondOrder)
        #expect(Set(firstOrder) == Set(0..<500))
    }

    // MARK: - Dependencies

    @Test func aBindingRunsWithTheViewModelsDependencies() async {
        let (names, greeted) = AsyncStream<String>.makeStream()
        let model = ViewModel(of: NameTag(), withDependencies: {
            $0[Greeter.self] = Greeter(greet: { name in greeted.yield(name); return "" })
        })

        model.binding(\.name, onChange: NameTag.Action.nameChanged).wrappedValue = "Ana"

        var iterator = names.makeAsyncIterator()
        #expect(await iterator.next() == "Ana")
    }

    // MARK: - TestViewModel

    @Test func twoTriggersThenTwoReceives() async {
        let model = TestViewModel(of: NumberLoader(fetchNumber: {
            await Task.yield()
            await Task.yield()
            return 42
        }))
        await model.trigger(.loadTapped) { $0.isLoading = true }
        await model.trigger(.loadTapped)
        await model.receive(.numberLoaded(42)) {
            $0.isLoading = false
            $0.number = 42
        }
        await model.receive(.numberLoaded(42))
        await model.finish()
    }

    @Test func anUnreplacedDependencyIsReportedOnce() async {
        let reports = OSAllocatedUnfairLock(initialState: 0)
        await withKnownIssue {
            let model = TestViewModel(of: GreetingInbox())
            await model.trigger(.greet)   // reads it three times
            await model.trigger(.greet)   // and three more
        } matching: { issue in
            reports.withLock { $0 += 1 }
            return issue.description.contains("IDGenerator")
        }
        #expect(reports.withLock { $0 } == 1)
    }

    @Test func missingDependenciesAreNamedSoTheNameCanBePasted() {
        enum Feature { struct Client {} }
        #expect(DependencyValues.name(of: Greeter.self) == "BuildUITests.Greeter")
        #expect(DependencyValues.name(of: PrivateClient.self) == "PrivateClient")
        #expect(DependencyValues.name(of: Feature.Client.self) == "Client")   // local: short name
    }

    @Test func catchesAReceiveThatNeverArrives() async {
        let model = TestViewModel(of: NumberLoader(fetchNumber: { 42 }))
        await withKnownIssue {
            await model.receive(.numberLoaded(42), timeout: .milliseconds(20))
        }
    }

    @Test func catchesTheWrongNavigation() async {
        let model = TestViewModel(of: Quiz())
        await model.trigger(.saveTapped) { $0.isSaving = true }
        await model.receive(.saved(quizID: 7)) { $0.isSaving = false }
        withKnownIssue {
            model.receiveNavigation(to: .previousScreen)
        }
    }

    @Test func catchesMissingNavigation() {
        let model = TestViewModel(of: Quiz())
        withKnownIssue {
            model.receiveNavigation(to: .previousScreen)
        }
    }
}
