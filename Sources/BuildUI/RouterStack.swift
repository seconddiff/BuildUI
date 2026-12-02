import SwiftUI

/// A `NavigationStack` driven by a `Router`.
///
/// Give it the root screen, and how to build the screen for each route:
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
///                 case .previousScreen: router.pop()
///                 }
///             })
///         } destination: { route in
///             switch route {
///             case .results(let quizID): ResultsView(…)
///             case .settings: SettingsView(…)
///             }
///         }
///     }
/// }
/// ```
public struct RouterStack<Route: Hashable, Root: View, Destination: View>: View {
    @Bindable private var router: Router<Route>
    private let root: Root
    private let destination: (Route) -> Destination

    public init(
        _ router: Router<Route>,
        @ViewBuilder root: () -> Root,
        @ViewBuilder destination: @escaping (Route) -> Destination
    ) {
        self.router = router
        self.root = root()
        self.destination = destination
    }

    public var body: some View {
        NavigationStack(path: $router.path) {
            root.navigationDestination(for: Route.self, destination: destination)
        }
    }
}
