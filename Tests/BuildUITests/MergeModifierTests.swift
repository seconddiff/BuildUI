import BuildUI
import BuildUITesting
import os
import Testing

/// Starts two pieces of work in one `.merge`, each reporting whether it was cancelled once its
/// gate opens.
private struct TwoParts: Updater {
    struct State: DefaultStateEquatable {}

    enum Action: Equatable {
        case startSurvivingClose
        case startWithOwnID
        case startReplacing
        case stopAll
        case stopFirst
    }

    enum NavigationAction: Equatable {}

    let gate: Gate
    let report: @Sendable (_ part: String, _ cancelled: Bool) -> Void

    private func part(_ name: String) -> Command<Self> {
        .run { [gate, report] _ in
            await gate.wait()
            report(name, Task.isCancelled)
        }
    }

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .startSurvivingClose:
            return .merge(part("first"), part("second")).keepsRunningAfterClose()
        case .startWithOwnID:
            return .merge(part("first").cancellable(id: "first"), part("second"))
                .cancellable(id: "all")
        case .startReplacing:
            return .merge(part("first"), part("second"))
                .cancellable(id: "all", cancelInFlight: true)
        case .stopAll:
            return .cancel(id: "all")
        case .stopFirst:
            return .cancel(id: "first")
        }
    }
}

@MainActor
struct MergeModifierTests {
    private let gate = Gate()
    private let reports = OSAllocatedUnfairLock(initialState: [String: [Bool]]())

    private func model() -> TestViewModel<TwoParts> {
        TestViewModel(of: TwoParts(gate: gate, report: { [reports] part, cancelled in
            reports.withLock { $0[part, default: []].append(cancelled) }
        }))
    }

    @Test func keepsRunningAfterCloseOnAMergeKeepsEveryPartRunning() async {
        let model = model()

        await model.trigger(.startSurvivingClose)
        model.close()
        await gate.open()
        await model.finish()

        #expect(reports.withLock { $0 } == ["first": [false], "second": [false]])
    }

    @Test func aPartsOwnIDWinsOverTheMergesID() async {
        let model = model()

        await model.trigger(.startWithOwnID)
        await model.trigger(.stopAll)   // stops only the part without an ID of its own
        await gate.open()
        await model.finish()

        #expect(reports.withLock { $0 } == ["first": [false], "second": [true]])
    }

    @Test func cancelInFlightOnAMergeReplacesEveryEarlierPart() async {
        let model = model()

        await model.trigger(.startReplacing)
        await model.trigger(.startReplacing)
        await gate.open()
        await model.finish()

        // The two runs of each part end together, in either order: compare without the order.
        let cancelledCounts = reports.withLock { $0.mapValues { runs in runs.filter { $0 }.count } }
        let runCounts = reports.withLock { $0.mapValues(\.count) }
        #expect(cancelledCounts == ["first": 1, "second": 1])
        #expect(runCounts == ["first": 2, "second": 2])
    }
}
