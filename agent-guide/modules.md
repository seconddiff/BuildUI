# BuildUI: Modules (multi-module apps)

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

Use this section when the app is split into feature modules. A single-module app skips it.

## Layout

Every module is its own local Swift package: `Modules/Gear/Package.swift` (contracts) and
`Modules/GearImplementation/Package.swift` (implementation, with the test target). A package's
dependencies are the modules it may import: another feature's implementation depends on
`.package(path: "../Gear")`, never on `../GearImplementation`:

| Module | Holds | Imports | Imported by |
|---|---|---|---|
| `Gear` (contracts) | `GearRoute`, `GearExit`, `DependencyInterface`s other features use | nothing, or BuildUI for a `DependencyInterface` | anything |
| `GearImplementation` | `GearFeature`, screens, stores, `liveValue`s | `Gear`, shared modules, other contracts | **the app only** |
| `QuizKit`-style shared module | models and stores every feature uses | BuildUI | anything |
| `Networking` | `Server`, public, knowing no feature's types | nothing | implementations only |
| App target | `AppRoute`, `AppView` | every implementation | nothing |

Compile every module like the app: in each `Package.swift`, give each target
`swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("NonisolatedNonsendingByDefault"), .enableUpcomingFeature("InferIsolatedConformances")]`.

## Contracts

```swift
// Gear
public enum GearRoute: Hashable, Sendable {      // where the feature opens, and its screens
    case list
    case details(gearID: Int)                     // IDs and display data only
}

public enum GearExit: Equatable, Sendable {      // where it leads outside itself; omit if nowhere
    case userProfile(userID: Int)
}

public struct GearClient: DependencyInterface {  // only if another module uses it
    public var gearCount: @Sendable (_ userID: Int) async throws -> Int
    public init(gearCount: @escaping @Sendable (_ userID: Int) async throws -> Int) {
        self.gearCount = gearCount
    }
    public static let testValue = GearClient(gearCount: { _ in 0 })
}
```

## Implementation: the entry point

```swift
// GearImplementation
public struct GearFeature: Feature {
    public init() {}

    public func view(for route: GearRoute, router: FeatureRouter<GearRoute, GearExit>) -> some View {
        switch route {
        case .list:
            GearListView(model: ViewModel(of: GearList()) { navigationAction in
                switch navigationAction {
                case .details(let id): router.push(.details(gearID: id))
                case .owner(let id): router.exit(.userProfile(userID: id))
                }
            })
        case .details(let id):
            GearDetailsView(model: ViewModel(of: GearDetails(), initialState: .init(gearID: id)) { navigationAction in
                switch navigationAction {
                case .previousScreen: router.back()
                }
            })
        }
    }
}

extension GearClient: @retroactive DependencyKey {   // the live value: data-layer.md
    // A real app calls the server here.
    public static let liveValue = GearClient(gearCount: { _ in 3 })
}

#Preview {
    FeatureStack(GearFeature(), root: .list)
}
```

- `view(for:router:)` is the feature's `AppView`: it creates every screen's view model and maps
  every `NavigationAction` to `router` calls. Screens stay `internal`.
- A feature without exits declares no `Exit` and takes `FeatureRouter<GearRoute, Never>`.
- A flow that needs a scoped store offers a public static function the app passes to `present`:
  `public static func newDraft(_ dependencies: inout DependencyValues) { dependencies[DraftStore.self] = DraftStore() }`.
- `FeatureRouter` has no `path`: replace a screen with `router.pop(); router.push(.next)`.
  `router.popToRoot()` goes back to the first screen of the stack the feature is in: inside a
  sheet, the sheet's first screen.
- Write `@retroactive DependencyKey` when the contracts are in another package, as in [Layout](#layout):
  without it Swift warns. Leave it out when both modules are in one package: there it is an error.

## The app

```swift
enum AppRoute: Hashable {
    case gear(GearRoute)
    case profile(ProfileRoute)
}

struct AppView: View {
    @State private var router = Router<AppRoute>()

    var body: some View {
        RouterStack(router) {
            screen(for: .gear(.list), router: router)
        } destination: { route, router in
            screen(for: route, router: router)
        }
    }

    @ViewBuilder
    private func screen(for route: AppRoute, router: Router<AppRoute>) -> some View {
        switch route {
        case .gear(let route):
            GearFeature().view(for: route, router: router.scope(AppRoute.gear) { exit in
                switch exit {
                case .userProfile(let id): router.push(.profile(.details(userID: id)))
                }
            })
        case .profile(let route):
            ProfileFeature().view(for: route, router: router.scope(AppRoute.profile))
        }
    }
}
```

The app imports every implementation module, including those it only links for live values
(`import QuizKitImplementation`).

## Rules

1. **Never import another feature's implementation module.** Import its contracts.
2. **Routes and exits never carry dependencies, closures or whole models.** IDs only; the
   destination reads models from a store.
3. **A feature never knows `AppRoute`.** It leaves with `router.exit(…)`; the app decides where.
4. **Keep contracts minimal.** Only what another module uses. Screens, updaters, stores used by
   one feature: `internal`.
5. **Shared stores are `DependencyInterface`s** in a shared module, with `liveValue` in its
   implementation module, so features never link the networking code. The data layer (API
   clients' live values, DTOs, mappers) lives in implementation modules; `Server` lives in its own
   `Networking` module; contracts and shared modules hold domain models only.
6. **Test each implementation in its own test target**, with `@testable import GearImplementation`.
   A test that checks only `Router`/`FeatureRouter` behaviour tests BuildUI, not the feature: test
   the updaters, and that every route builds:

   ```swift
   @Test func everyRouteHasAScreen() {
       let router = Router<HostRoute>().scope(HostRoute.gear) { (_: GearExit) in }
       _ = GearFeature().view(for: .list, router: router)
       _ = GearFeature().view(for: .details(gearID: 1), router: router)
   }
   ```
