/// Describes how a screen's state changes when an action happens.
///
/// This is the "logic" half of a screen. It has no UI and no stored state of its own: it receives
/// the current state and an action, updates the state, and returns what to do next as a `Command`:
/// async work, navigation, or `.none`.
///
/// ```swift
/// struct Counter: Updater {
///     struct State: Equatable {
///         var count = 0
///     }
///
///     enum Action {
///         case incrementTapped
///         case decrementTapped
///     }
///
///     func update(_ state: inout State, with action: Action) -> Command<Self> {
///         switch action {
///         case .incrementTapped:
///             state.count += 1
///             return .none
///         case .decrementTapped:
///             state.count -= 1
///             return .none
///         }
///     }
/// }
/// ```
///
/// Updaters run on the main actor, where SwiftUI runs, so they compile the same in apps whose
/// code is on the main actor by default. Commands run off it: capture the dependencies a command
/// uses, `.run { [api] trigger in … }`. Tests that call `update(_:with:)` directly need
/// `@MainActor`.
@MainActor
public protocol Updater {
    /// Everything the view needs to render.
    associatedtype State

    /// Everything that can happen on the screen, usually named after what the user did.
    associatedtype Action

    /// Where the screen can ask to go, sent with `.navigate(to:)`. Name every case after a
    /// destination, going back included: `case showResults(quizID: Int)`, `case previousScreen`.
    ///
    /// Leave it out when the screen does not navigate: it is then `Never`, an enum with no cases,
    /// so `.navigate(to:)` cannot be called at all.
    associatedtype NavigationAction = Never

    /// The only place where `State` changes. Returns the work to do next, if any.
    func update(_ state: inout State, with action: Action) -> Command<Self>
}
