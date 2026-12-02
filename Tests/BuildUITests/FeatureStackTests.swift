import BuildUI
import SwiftUI
import Testing

/// Records what each screen it builds sees: its route, its router, and the cart store it gets.
struct ProbeFeature: Feature {
    let built: (ShopRoute, FeatureRouter<ShopRoute, ShopExit>, CartStore) -> Void

    func view(for route: ShopRoute, router: FeatureRouter<ShopRoute, ShopExit>) -> some View {
        let _ = built(route, router, Dependency(CartStore.self).wrappedValue)
        Text("Screen")
    }
}

@MainActor
struct FeatureStackTests {
    @Test func itStartsAtTheRootRoute() {
        var routes: [ShopRoute] = []
        _ = FeatureStack(ProbeFeature { route, _, _ in routes.append(route) }, root: .checkout).body
        #expect(routes == [.checkout])
    }

    @Test func screensGetTheChangedDependencies() {
        let sandboxStore = CartStore()
        var seen: CartStore?
        _ = FeatureStack(ProbeFeature { _, _, store in seen = store }, root: .products) { _ in
        } withDependencies: {
            $0[CartStore.self] = sandboxStore
        }.body
        #expect(seen === sandboxStore)
    }

    @Test func exitsGoToOnExit() {
        var router: FeatureRouter<ShopRoute, ShopExit>?
        var exits: [ShopExit] = []
        _ = FeatureStack(ProbeFeature { _, r, _ in router = r }, root: .products) { exits.append($0) }.body

        router?.exit(.signIn)

        #expect(exits == [.signIn])
    }

    @Test func aFeatureWithoutExitsNeedsNoHandler() {
        _ = FeatureStack(AboutFeature(), root: .products).body
    }
}
