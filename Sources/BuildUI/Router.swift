import Observation

/// Owns an app's navigation state: the stack of routes pushed on top of the root screen.
///
/// `Route` is the app's own enum of every place it can go. The router is the one place that
/// knows every screen, so screens never refer to each other: an updater asks to go somewhere with
/// `.navigate(to:)`, and the router decides what that means.
///
/// ```swift
/// enum AppRoute: Hashable {
///     case results(quizID: Int)
///     case settings
/// }
///
/// let router = Router<AppRoute>()
/// router.push(.results(quizID: 7))
/// router.pop()
/// ```
///
/// Navigation is plain state, so it can be tested, restored, or set from a deep link:
/// `Router(path: [.settings])`.
@MainActor
@Observable
public final class Router<Route: Hashable> {
    /// The routes on top of the root screen, from bottom to top. Empty means only the root shows.
    public var path: [Route]

    public init(path: [Route] = []) {
        self.path = path
    }

    /// Shows `route` on top of the current screen.
    public func push(_ route: Route) {
        path.append(route)
    }

    /// Goes back one screen. Does nothing on the root screen.
    public func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    /// Goes back to the root screen.
    public func popToRoot() {
        path.removeAll()
    }
}
