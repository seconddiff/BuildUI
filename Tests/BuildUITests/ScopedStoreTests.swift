import BuildUI
import Testing

// MARK: - A scoped store for a two-step "create gear" flow

struct GearDraft: Equatable, Sendable {
    var name = ""
    var maxDistanceKm = 0
}

/// Lives only as long as the "create gear" sheet. Both steps of the flow edit the same draft.
final class GearDraftStore: DependencyKey {
    let draft = Shared(GearDraft())

    // Outside a flow there is no draft; these exist because every dependency needs them.
    static let liveValue = GearDraftStore()
    static let testValue = GearDraftStore()
}

enum GearRoute: Hashable {
    case gearList
    case gearName
    case gearLimits
}

/// Step 1: names the gear.
struct GearNameStep: Updater {
    struct State: DefaultStateEquatable {}

    enum Action: Equatable {
        case nameChanged(String)
    }

    @Dependency(GearDraftStore.self) var draftStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .nameChanged(let name):
            draftStore.draft.update { $0.name = name }
            return .none
        }
    }
}

/// Step 2: shows the name from step 1. It never talks to step 1, only to the draft.
struct GearLimitsStep: Updater {
    struct State: DefaultStateEquatable {
        var title = ""
    }

    enum Action: Equatable {
        case appeared
        case draftChanged(GearDraft)
    }

    @Dependency(GearDraftStore.self) var draftStore

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .listen(to: draftStore.draft.values(), onEach: Action.draftChanged)
                .cancellable(id: "draft", cancelInFlight: true)
        case .draftChanged(let draft):
            state.title = "Limits for \(draft.name)"
            return .none
        }
    }
}

/// Reads the store the way a screen would, where `router` builds its screens.
@MainActor
private func draftStore(in router: Router<GearRoute>) -> GearDraftStore {
    router.withDependencies { Dependency(GearDraftStore.self).wrappedValue }
}

// MARK: - Tests

@MainActor
struct ScopedStoreTests {
    @Test func screensInTheFlowShareOneStore() async throws {
        let root = Router<GearRoute>()
        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = GearDraftStore() })
        let flow = try #require(root.presented).router

        // How RouterStack builds the two screens of the sheet.
        let nameStep = flow.withDependencies { ViewModel(of: GearNameStep()) }
        flow.push(.gearLimits)
        let limitsStep = flow.withDependencies { ViewModel(of: GearLimitsStep()) }

        limitsStep.trigger(.appeared)
        nameStep.trigger(.nameChanged("Trail shoes"))

        for _ in 0..<100 where limitsStep.title != "Limits for Trail shoes" {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(limitsStep.title == "Limits for Trail shoes")
    }

    @Test func screensOutsideTheFlowNeverSeeIt() throws {
        let root = Router<GearRoute>()
        let scoped = GearDraftStore()
        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = scoped })

        #expect(draftStore(in: try #require(root.presented).router) === scoped)
        #expect(draftStore(in: root) !== scoped)
    }

    @Test func eachTimeTheFlowOpensItGetsAFreshStore() throws {
        let root = Router<GearRoute>()
        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = GearDraftStore() })
        let first = draftStore(in: try #require(root.presented).router)
        try #require(root.presented).router.dismiss()

        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = GearDraftStore() })
        #expect(draftStore(in: try #require(root.presented).router) !== first)
    }

    @Test func sheetsOpenedInsideTheFlowShareItToo() throws {
        let root = Router<GearRoute>()
        let scoped = GearDraftStore()
        root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = scoped })

        let flow = try #require(root.presented).router
        flow.present(.gearLimits)

        #expect(draftStore(in: try #require(flow.presented).router) === scoped)
    }

    @Test func closingTheFlowFreesTheStore() throws {
        let root = Router<GearRoute>()
        weak var scoped: GearDraftStore?
        do {
            let store = GearDraftStore()
            scoped = store
            root.present(.gearName, withDependencies: { $0[GearDraftStore.self] = store })
        }
        #expect(scoped != nil)

        try #require(root.presented).router.dismiss()

        #expect(scoped == nil)
    }
}
