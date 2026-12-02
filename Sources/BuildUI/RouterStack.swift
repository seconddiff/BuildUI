import SwiftUI

/// A `NavigationStack` driven by a `Router`, which also shows the router's sheets and full-screen
/// covers, each with its own stack.
///
/// Give it the root screen, and how to build the screen for each route. `destination` also gets
/// the router of the stack the screen appears in: navigate with that one, so a screen pushed
/// inside a sheet stays inside the sheet.
///
/// Screens are built with their router's dependencies, so a provider created in `root` or
/// `destination` gets the scoped stores given to `Router.present(_:as:withDependencies:)`.
/// Only those do: a provider created later inside a view's `body`, such as for a local
/// `.sheet(isPresented:)`, gets the app's values. Show the flow's screens with the router.
///
/// ```swift
/// struct AppView: View {
///     @State private var router = Router<AppRoute>()
///
///     var body: some View {
///         RouterStack(router) {
///             QuizView(provider: ViewStateProvider(of: Quiz()) { navigationAction in
///                 switch navigationAction {
///                 case .showResults(let quizID): router.push(.results(quizID: quizID))
///                 case .previousScreen: router.back()
///                 }
///             })
///         } destination: { route, router in
///             switch route {
///             case .results(let quizID): ResultsView(…)   // navigates with `router`
///             case .settings: SettingsView(…)
///             }
///         }
///     }
/// }
/// ```
public struct RouterStack<Route: Hashable, Root: View, Destination: View>: View {
    @Bindable private var router: Router<Route>
    private let root: Root
    private let destination: (Route, Router<Route>) -> Destination

    public init(
        _ router: Router<Route>,
        @ViewBuilder root: () -> Root,
        @ViewBuilder destination: @escaping (Route, Router<Route>) -> Destination
    ) {
        self.router = router
        self.root = router.withDependencies(root)
        self.destination = destination
    }

    public var body: some View {
        NavigationStack(path: $router.path) {
            root.navigationDestination(for: Route.self) { route in
                router.withDependencies { destination(route, router) }
            }
        }
        .sheet(item: presentation(.sheet)) { presented in
            presentedStack(presented)
        }
        #if os(iOS)
        .fullScreenCover(item: presentation(.fullScreenCover)) { presented in
            presentedStack(presented)
        }
        #else
        .sheet(item: presentation(.fullScreenCover)) { presented in
            presentedStack(presented)
        }
        #endif
    }

    /// The router's presentation, if it has this style. Swiping a sheet away sets it to `nil`.
    /// A binding only clears the presentation it was showing, so a sheet being swiped away never
    /// clears a full-screen cover the app presented in its place, or the other way around.
    private func presentation(_ style: Router<Route>.PresentationStyle) -> Binding<Router<Route>.Presentation?> {
        let showing = router.presented?.style == style ? router.presented?.id : nil
        return Binding(
            get: { router.presented?.style == style ? router.presented : nil },
            set: { if $0 == nil, let showing, router.presented?.id == showing { router.presented = nil } }
        )
    }

    /// A new stack for a presented route, run by its own router. Presented stacks can present
    /// again, so this type contains itself; `AnyView` breaks that loop for the compiler.
    /// The new stack builds its screens with `presented.router`'s dependencies by itself.
    private func presentedStack(_ presented: Router<Route>.Presentation) -> AnyView {
        AnyView(
            RouterStack<Route, Destination, Destination>(presented.router) {
                destination(presented.route, presented.router)
            } destination: { route, router in
                destination(route, router)
            }
        )
    }
}
