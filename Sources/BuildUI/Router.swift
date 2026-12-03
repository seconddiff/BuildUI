import Observation

/// Owns the navigation state of one navigation stack: the routes pushed on top of its root screen,
/// and the sheet or full-screen cover it presents, if any.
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
/// router.push(.results(quizID: 7))         // on top, in this stack
/// router.present(.settings)                // in a sheet, with its own stack and router
/// router.back()                            // pops, or closes the sheet when nothing is left to pop
/// ```
///
/// Navigation is plain state, so it can be tested, restored, or set from a deep link:
/// `Router(path: [.settings])`. A deep link comes from outside the app: build routes only from
/// values you have checked, and make every screen cope with an ID that does not exist.
@MainActor
@Observable
public final class Router<Route: Hashable> {
    /// How a route is presented over the current screen.
    public enum PresentationStyle: Sendable {
        /// A card the user can swipe down.
        case sheet
        /// Covers the whole screen, and can only be closed by the app. Shown as a sheet on macOS.
        case fullScreenCover
    }

    /// A route presented over this router's stack. It has its own `router`, for its own stack.
    public struct Presentation: Identifiable {
        /// The first screen of the presented stack.
        public let route: Route
        /// A sheet or a full-screen cover.
        public let style: PresentationStyle
        /// The router of the presented stack.
        public let router: Router<Route>

        /// Its router's identity: a new presentation of the same route is a new sheet.
        public var id: ObjectIdentifier { ObjectIdentifier(router) }
    }

    /// The routes on top of the root screen, from bottom to top. Empty means only the root shows.
    public var path: [Route]

    /// What this router presents over its stack, if anything.
    public internal(set) var presented: Presentation?

    /// The router that presented this one, if this one runs a sheet or full-screen cover.
    @ObservationIgnored private weak var parent: Router<Route>?

    /// The dependencies every screen in this stack is created with: the ones in effect where the
    /// router was created, plus those given to `present(_:as:withDependencies:)`.
    @ObservationIgnored package private(set) var dependencies: DependencyValues

    public init(path: [Route] = []) {
        self.path = path
        self.dependencies = DependencyValues.current
    }

    // MARK: - In this stack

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

    // MARK: - Over this stack

    /// Presents `route` over the current screen, in a new stack with its own router.
    ///
    /// Screens shown in it navigate with that router: pushes stay inside the sheet, and `back()`
    /// on its first screen closes it.
    ///
    /// A router shows one presentation at a time: dismiss the current one before presenting
    /// another, as SwiftUI may not show a new one while the old one is still animating away.
    ///
    /// - Parameter withDependencies: Dependencies for the presented flow only, such as a scoped
    ///   store that its screens share. Every screen in the presented stack gets them, including
    ///   screens pushed or presented from it; screens outside never do. They are freed when the
    ///   presentation closes:
    ///
    ///   ```swift
    ///   router.present(.createGear, withDependencies: {
    ///       $0[GearDraftStore.self] = GearDraftStore()
    ///   })
    ///   ```
    public func present(
        _ route: Route,
        as style: PresentationStyle = .sheet,
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        let child = Router(path: [])
        child.parent = self
        child.dependencies = dependencies
        changeDependencies(&child.dependencies)
        presented = Presentation(route: route, style: style, router: child)
    }

    /// Runs `body` with this stack's dependencies, so view models it creates get them.
    /// `RouterStack` builds every screen of the stack this way.
    package func withDependencies<Result>(_ body: () -> Result) -> Result {
        DependencyValues.$current.withValue(dependencies, operation: body)
    }

    /// Closes the sheet or full-screen cover this router runs in. Does nothing for the root router,
    /// or once this router's sheet has closed or been replaced.
    public func dismiss() {
        guard let parent, parent.presented?.router === self else { return }
        parent.presented = nil
    }

    /// Goes back the way a back button would: pops a screen, or, on the first screen of a sheet or
    /// full-screen cover, closes it.
    ///
    /// Use it for a screen's `previousScreen`, so the screen works the same pushed or presented.
    public func back() {
        if path.isEmpty {
            dismiss()
        } else {
            pop()
        }
    }
}
