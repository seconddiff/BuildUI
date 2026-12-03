import BuildUI
import SwiftUI
import Testing

// MARK: - A feature, as its contracts module would declare it

enum ShopRoute: Hashable, Sendable {
    case products
    case product(id: Int)
    case checkout
}

enum ShopExit: Equatable, Sendable {
    case signIn
}

// MARK: - Its implementation

final class CartStore: DependencyKey {
    let items = Shared<[Int]>([])
    static let liveValue = CartStore()
    static let testValue = CartStore()
}

struct Products: Updater {
    struct State: DefaultStateEquatable {}
    enum Action: Equatable { case productTapped(Int), checkoutTapped, signInTapped }
    enum NavigationAction: Equatable { case product(id: Int), checkout, signIn }

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .productTapped(let id): .navigate(to: .product(id: id))
        case .checkoutTapped: .navigate(to: .checkout)
        case .signInTapped: .navigate(to: .signIn)
        }
    }
}

struct ProductsView: View {
    @State var model: ViewModelOf<Products>
    var body: some View { Text("Products") }
}

struct ShopFeature: Feature {
    /// The view models it builds, so tests can drive them.
    let built: (ViewModelOf<Products>) -> Void

    func view(for route: ShopRoute, router: FeatureRouter<ShopRoute, ShopExit>) -> some View {
        switch route {
        case .products:
            let model = ViewModel(of: Products()) { navigationAction in
                switch navigationAction {
                case .product(let id): router.push(.product(id: id))
                case .checkout: router.present(.checkout, withDependencies: {
                    $0[CartStore.self] = CartStore()
                })
                case .signIn: router.exit(.signIn)
                }
            }
            let _ = built(model)
            ProductsView(model: model)
        case .product(let id):
            Text("Product \(id)")
        case .checkout:
            Text("Checkout")
        }
    }
}

/// A feature that never leaves itself: no `Exit`.
struct AboutFeature: Feature {
    func view(for route: ShopRoute, router: FeatureRouter<ShopRoute, Never>) -> some View {
        Text("About")
    }
}

// MARK: - The host app

enum HostRoute: Hashable {
    case shop(ShopRoute)
    case about(ShopRoute)
    case signIn
}

@MainActor
struct FeatureTests {
    /// Builds the products screen the way a host's `destination` would, and returns its model.
    private func productsScreen(
        in router: Router<HostRoute>,
        onExit: @escaping (ShopExit) -> Void = { _ in }
    ) throws -> ViewModelOf<Products> {
        var model: ViewModelOf<Products>?
        _ = ShopFeature { model = $0 }
            .view(for: .products, router: router.scope(HostRoute.shop, onExit: onExit))
        return try #require(model)
    }

    @Test func pushesAreWrappedInTheHostsRoute() async throws {
        let router = Router<HostRoute>()
        let model = try productsScreen(in: router)

        await model.triggerAndWait(.productTapped(7))

        #expect(router.path == [.shop(.product(id: 7))])
    }

    @Test func presentingOpensTheFeaturesRouteWithItsDependencies() async throws {
        let router = Router<HostRoute>()
        let model = try productsScreen(in: router)

        await model.triggerAndWait(.checkoutTapped)

        let presented = try #require(router.presented)
        #expect(presented.route == .shop(.checkout))
        #expect(presented.style == .sheet)
        let scoped = presented.router.withDependencies { Dependency(CartStore.self).wrappedValue }
        let global = router.withDependencies { Dependency(CartStore.self).wrappedValue }
        #expect(scoped !== global)
    }

    @Test func fullScreenCoverIsPassedOn() {
        let router = Router<HostRoute>()
        router.scope(HostRoute.shop).present(.checkout, as: .fullScreenCover)
        #expect(router.presented?.style == .fullScreenCover)
    }

    @Test func exitsGoToTheHost() async throws {
        let router = Router<HostRoute>()
        var exits: [ShopExit] = []
        let model = try productsScreen(in: router) { exit in
            exits.append(exit)
            router.push(.signIn)
        }

        await model.triggerAndWait(.signInTapped)

        #expect(exits == [.signIn])
        #expect(router.path == [.signIn])
    }

    @Test func backPopsThenClosesTheSheet() throws {
        let root = Router<HostRoute>()
        root.scope(HostRoute.shop).present(.checkout)
        let sheet = try #require(root.presented).router
        let feature = sheet.scope(HostRoute.shop)

        feature.push(.product(id: 1))
        feature.back()
        #expect(sheet.path.isEmpty)
        #expect(root.presented != nil)

        feature.back()
        #expect(root.presented == nil)
    }

    @Test func popAndDismissReachTheHostsRouter() throws {
        let root = Router<HostRoute>(path: [.shop(.products), .shop(.product(id: 1))])
        let feature = root.scope(HostRoute.shop)
        feature.pop()
        #expect(root.path == [.shop(.products)])

        feature.present(.checkout)
        try #require(root.presented).router.scope(HostRoute.shop).dismiss()
        #expect(root.presented == nil)
    }

    @Test func popToRootEmptiesTheStackTheFeatureIsIn() throws {
        let root = Router<HostRoute>(path: [.signIn, .shop(.products), .shop(.product(id: 1))])
        root.scope(HostRoute.shop).popToRoot()
        #expect(root.path.isEmpty)

        root.scope(HostRoute.shop).present(.checkout)
        let sheet = try #require(root.presented).router
        sheet.scope(HostRoute.shop).push(.product(id: 2))
        sheet.scope(HostRoute.shop).popToRoot()
        #expect(sheet.path.isEmpty)
        #expect(root.presented != nil)   // the sheet stays: only its stack is emptied
    }

    @Test func aHostShowsFeaturesInItsRouterStack() {
        let router = Router<HostRoute>()
        let stack = RouterStack(router) {
            ShopFeature { _ in }.view(for: .products, router: router.scope(HostRoute.shop) { _ in
                router.push(.signIn)
            })
        } destination: { route, router in
            switch route {
            case .shop(let route):
                ShopFeature { _ in }.view(for: route, router: router.scope(HostRoute.shop) { _ in
                    router.push(.signIn)
                })
            case .about(let route):
                AboutFeature().view(for: route, router: router.scope(HostRoute.about))
            case .signIn:
                Text("Sign in")
            }
        }
        _ = stack.body
    }
}
