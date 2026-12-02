/// Describes how a screen's state changes when an action happens.
///
/// This is the "logic" half of a screen. It has no UI, no async work (yet), and no
/// stored state of its own: it receives the current state and an action, and updates the state.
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
///     func update(_ state: inout State, with action: Action) {
///         switch action {
///         case .incrementTapped: state.count += 1
///         case .decrementTapped: state.count -= 1
///         }
///     }
/// }
/// ```
public protocol Updater {
    /// Everything the view needs to render.
    associatedtype State

    /// Everything that can happen on the screen, usually named after what the user did.
    associatedtype Action

    /// The only place where `State` changes.
    func update(_ state: inout State, with action: Action)
}
