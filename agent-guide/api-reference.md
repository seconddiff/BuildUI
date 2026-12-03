# BuildUI: API reference

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

```swift
// Updater
protocol Updater {                              // @MainActor
    associatedtype State
    associatedtype Action
    associatedtype NavigationAction = Never
    func update(_ state: inout State, with action: Action) -> Command<Self>
}
protocol DefaultInitializable { init() }      // State that can start empty
typealias DefaultStateEquatable = Equatable & DefaultInitializable   // State with init()

// Command<U>
static var none: Self
static func run(_ operation: @escaping @Sendable (Trigger<U.Action>) async -> Void) -> Self
static func listen<Element: Sendable>(
    to stream: AsyncStream<Element>,
    onEach action: @escaping @Sendable (Element) -> U.Action
) -> Self
static func merge(_ commands: Self...) -> Self
static func cancel(id: some Hashable) -> Self
static func navigate(to navigationAction: U.NavigationAction) -> Self
func cancellable(id: some Hashable, cancelInFlight: Bool = false) -> Self
func keepsRunningAfterClose() -> Self
// Trigger<Action>: await trigger(.action)  (callAsFunction; does nothing once cancelled)

// ViewModel<U> (typealias ViewModelOf<U>)
init(
    of: U,
    initialState: U.State,
    onNavigation: ((U.NavigationAction) -> Void)? = nil,
    withDependencies: (inout DependencyValues) -> Void = { _ in }
)
init(of: U, onNavigation: …, withDependencies: …)                       // when State: DefaultInitializable
var state: U.State                                                       // also model.someField
func trigger(_ action: U.Action)
func triggerAndWait(_ action: U.Action) async
func binding<Value>(_ keyPath: KeyPath<U.State, Value>, onChange: @escaping (Value) -> U.Action) -> Binding<Value>
func binding<Value>(_ keyPath: KeyPath<U.State, Value>, onChange: U.Action) -> Binding<Value>

// View
func onLoad(perform action: @escaping () -> Void) -> some View

// Router<Route: Hashable>
init(path: [Route] = [])
var path: [Route]
func push(_ route: Route); func pop(); func popToRoot()
func present(
    _ route: Route,
    as style: PresentationStyle = .sheet,
    withDependencies: (inout DependencyValues) -> Void = { _ in }
)
func dismiss(); func back()
var presented: Presentation?                    // read-only: what is presented now
enum PresentationStyle { case sheet, fullScreenCover }
struct Presentation: Identifiable {             // the presented route, and its own router
    let route: Route; let style: PresentationStyle; let router: Router<Route>
}
// RouterStack(router) { root } destination: { route, router in … }

// Dependencies
protocol DependencyInterface: Sendable {      // declare in a contracts module when others use it
    static var testValue: Self { get }
    static var previewValue: Self { get }       // = testValue unless given
}
protocol DependencyKey: DependencyInterface {   // the usual dependency: all three values
    static var liveValue: Self { get }
}
@Dependency(Client.self) var client
// DependencyValues: $0[Client.self] = value
// DependencyValues() is empty: tests use it to check a function that changes dependencies

// Stores
final class Shared<Value: Sendable> {
    init(_ value: Value)
    var value: Value                                         // read-only
    func update(_ change: (inout Value) -> Void)             // never touch this Shared inside
    func values() -> AsyncStream<Value>                      // the value now, then every change
}
final class Broadcast<Event: Sendable> { init(); func send(_:); func values() -> AsyncStream<Event> }

// Modules
protocol Feature {                              // @MainActor
    associatedtype Route                        // make it Hashable, to embed it in the app's routes
    associatedtype Exit = Never
    associatedtype Content: View
    @ViewBuilder func view(for route: Route, router: FeatureRouter<Route, Exit>) -> Content
}
// FeatureRouter<Route, Exit>
func push(_:); func pop(); func popToRoot(); func dismiss(); func back(); func exit(_ exit: Exit)
func present(_ route: Route, as style: PresentationStyle = .sheet, withDependencies: … = { _ in })
enum PresentationStyle { case sheet, fullScreenCover }
// Router
func scope<R, Exit>(_ embed: (R) -> Route, onExit: (Exit) -> Void) -> FeatureRouter<R, Exit>
func scope<R>(_ embed: (R) -> Route) -> FeatureRouter<R, Never>
// FeatureStack(feature, root:, path: [] , onExit: = { _ in }, withDependencies: = { _ in })

// BuildUITesting: TestViewModel<U> (State: Equatable)
init(of: U, initialState: U.State, withDependencies: …)                  // trailing closure = dependencies
init(of: U, withDependencies: …)                                         // when State: DefaultInitializable
var state: U.State
func trigger(_ action: U.Action, _ expectedChange: ((inout U.State) -> Void)? = nil) async
func receive(_ action: U.Action, timeout: Duration = .seconds(1), _ expectedChange: …) async
func receiveNavigation(to: U.NavigationAction)
func close()
func finish(timeout: Duration = .seconds(1)) async
```
