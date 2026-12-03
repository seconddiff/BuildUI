import SwiftUI

/// A feature's entry point: how a host app shows the feature without knowing its screens.
///
/// A feature lives in its own module. Its contracts module declares where it can be opened, its
/// `Route`, and where it can lead outside itself, its `Exit`. Its implementation module conforms to
/// `Feature` and builds the screen for each route:
///
/// ```swift
/// // Gear (contracts module)
/// public enum GearRoute: Hashable, Sendable {
///     case list
///     case details(gearID: Int)
/// }
/// public enum GearExit: Sendable {
///     case userProfile(userID: Int)
/// }
///
/// // GearImplementation
/// public struct GearFeature: Feature {
///     public init() {}
///
///     public func view(for route: GearRoute, router: FeatureRouter<GearRoute, GearExit>) -> some View {
///         switch route {
///         case .list:
///             GearListView(model: ViewModel(of: GearList()) { navigationAction in
///                 switch navigationAction {
///                 case .details(let id): router.push(.details(gearID: id))      // inside the feature
///                 case .owner(let id): router.exit(.userProfile(userID: id))    // the host decides
///                 }
///             })
///         case .details(let id):
///             GearDetailsView(model: ViewModel(of: GearDetails(), initialState: .init(gearID: id)) { _ in
///                 router.back()
///             })
///         }
///     }
/// }
/// ```
///
/// The host app embeds each feature's routes in its own, and shows a feature with
/// `Router.scope(_:onExit:)`:
///
/// ```swift
/// enum AppRoute: Hashable {
///     case gear(GearRoute)
///     case profile(ProfileRoute)
/// }
///
/// RouterStack(router) { … } destination: { route, router in
///     switch route {
///     case .gear(let route):
///         GearFeature().view(for: route, router: router.scope(AppRoute.gear) { exit in
///             switch exit {
///             case .userProfile(let id): router.push(.profile(.details(userID: id)))
///             }
///         })
///     case .profile(let route):
///         ProfileFeature().view(for: route, router: router.scope(AppRoute.profile))
///     }
/// }
/// ```
@MainActor
public protocol Feature {
    /// Where the feature can be opened, and the screens it pushes or presents. Declared in the
    /// feature's contracts module. Cases carry only data, such as IDs, never dependencies.
    /// Make it `Hashable`, so the host app can put it in its own route enum.
    associatedtype Route

    /// Where the feature can lead outside itself, for the host app to decide. Leave it out when the
    /// feature never leads anywhere else.
    associatedtype Exit = Never

    /// The view `view(for:router:)` builds. Inferred: never declare it.
    associatedtype Content: View

    /// The screen for `route`. Create each screen's view model here, so it gets the router's
    /// dependencies, and navigate with `router`.
    @ViewBuilder
    func view(for route: Route, router: FeatureRouter<Route, Exit>) -> Content
}

/// How a feature navigates: with its own routes, without knowing the host app's.
///
/// Made by the host with `Router.scope(_:onExit:)`. Every call goes to the host's router: a pushed
/// route is wrapped in the host's route type and shown in the same navigation stack.
@MainActor
public struct FeatureRouter<Route, Exit> {
    private let pushRoute: (Route) -> Void
    private let presentRoute: (Route, PresentationStyle, (inout DependencyValues) -> Void) -> Void
    private let popScreen: () -> Void
    private let popAll: () -> Void
    private let dismissPresentation: () -> Void
    private let goBack: () -> Void
    private let leave: (Exit) -> Void

    /// How a route is presented over the current screen.
    public enum PresentationStyle: Sendable {
        /// A card the user can swipe down.
        case sheet
        /// Covers the whole screen, and can only be closed by the app. Shown as a sheet on macOS.
        case fullScreenCover
    }

    init<HostRoute: Hashable>(
        router: Router<HostRoute>,
        embed: @escaping (Route) -> HostRoute,
        onExit: @escaping (Exit) -> Void
    ) {
        pushRoute = { router.push(embed($0)) }
        presentRoute = { route, style, changeDependencies in
            let hostStyle: Router<HostRoute>.PresentationStyle = switch style {
            case .sheet: .sheet
            case .fullScreenCover: .fullScreenCover
            }
            router.present(embed(route), as: hostStyle, withDependencies: changeDependencies)
        }
        popScreen = { router.pop() }
        popAll = { router.popToRoot() }
        dismissPresentation = { router.dismiss() }
        goBack = { router.back() }
        leave = onExit
    }

    /// Shows `route` on top of the current screen.
    public func push(_ route: Route) {
        pushRoute(route)
    }

    /// Presents `route` in a sheet or full-screen cover, optionally with scoped dependencies.
    public func present(
        _ route: Route,
        as style: PresentationStyle = .sheet,
        withDependencies changeDependencies: @escaping (inout DependencyValues) -> Void = { _ in }
    ) {
        presentRoute(route, style, changeDependencies)
    }

    /// Goes back one screen.
    public func pop() {
        popScreen()
    }

    /// Goes back to the first screen of the navigation stack the feature is shown in: the sheet's
    /// first screen inside a sheet, the app's first screen in the app's own stack. That screen
    /// may belong to another feature.
    public func popToRoot() {
        popAll()
    }

    /// Closes the sheet or full-screen cover the current screen is in.
    public func dismiss() {
        dismissPresentation()
    }

    /// Goes back the way a back button would: pops, or closes the sheet on its first screen.
    public func back() {
        goBack()
    }

    /// Leaves the feature: the host app decides where `exit` leads.
    public func exit(_ exit: Exit) {
        leave(exit)
    }
}

extension Router {
    /// A router for a feature whose routes the host wraps in its own, such as
    /// `case gear(GearRoute)`.
    ///
    /// - Parameters:
    ///   - embed: Wraps a feature route in the host's route type, usually the enum case itself:
    ///     `AppRoute.gear`.
    ///   - onExit: Decides where each of the feature's exits leads.
    public func scope<FeatureRoute, Exit>(
        _ embed: @escaping (FeatureRoute) -> Route,
        onExit: @escaping (Exit) -> Void
    ) -> FeatureRouter<FeatureRoute, Exit> {
        FeatureRouter(router: self, embed: embed, onExit: onExit)
    }

    /// A router for a feature that never leads outside itself.
    public func scope<FeatureRoute>(
        _ embed: @escaping (FeatureRoute) -> Route
    ) -> FeatureRouter<FeatureRoute, Never> {
        FeatureRouter(router: self, embed: embed, onExit: { _ in })
    }
}
