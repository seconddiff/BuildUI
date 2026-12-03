import SwiftUI

/// Runs one feature on its own, in its own navigation stack: to work on a feature module without
/// building the whole app, in a small sandbox app or in a preview.
///
/// The feature navigates exactly as it does in the app: pushes and sheets stay inside this stack.
/// The feature's exits, which the app would handle, go to `onExit`.
///
/// ```swift
/// // A sandbox app for the Gear module: links Gear and GearImplementation only.
/// @main
/// struct GearSandboxApp: App {
///     var body: some Scene {
///         WindowGroup {
///             FeatureStack(GearFeature(), root: .list) { exit in
///                 print("Gear wants to leave:", exit)
///             } withDependencies: {
///                 $0[ProfileClient.self] = .previewValue   // a module this sandbox does not link
///             }
///         }
///     }
/// }
///
/// #Preview {
///     FeatureStack(GearFeature(), root: .details(gearID: 1))
/// }
/// ```
public struct FeatureStack<F: Feature>: View where F.Route: Hashable {
    @State private var router: Router<F.Route>
    private let feature: F
    private let root: F.Route
    private let onExit: (F.Exit) -> Void

    /// Runs `feature` from `root`, in a navigation stack of its own.
    ///
    /// - Parameters:
    ///   - feature: The feature to run.
    ///   - root: The route of the first screen.
    ///   - path: Routes already pushed on top of the first screen, to start deeper in the feature.
    ///   - onExit: What happens when the feature leaves itself. Ignored when left out. The trailing
    ///     closure, as with `ViewModel`'s navigation handler.
    ///   - withDependencies: Changes the dependencies every screen of the feature is created with,
    ///     such as a value for a dependency whose implementation this app does not link.
    public init(
        _ feature: F,
        root: F.Route,
        path: [F.Route] = [],
        onExit: @escaping (F.Exit) -> Void = { _ in },
        withDependencies changeDependencies: (inout DependencyValues) -> Void = { _ in }
    ) {
        var dependencies = DependencyValues.current
        changeDependencies(&dependencies)
        _router = State(initialValue: DependencyValues.$current.withValue(dependencies) {
            Router(path: path)
        })
        self.feature = feature
        self.root = root
        self.onExit = onExit
    }

    public var body: some View {
        RouterStack(router) {
            feature.view(for: root, router: router.scope({ $0 }, onExit: onExit))
        } destination: { route, router in
            feature.view(for: route, router: router.scope({ $0 }, onExit: onExit))
        }
    }
}
