/// Async work an updater asks for, such as loading from an API.
///
/// `update(_:with:)` must stay quick and synchronous, so it cannot `await` anything. Instead it
/// returns a `Command` describing the work, and the provider runs it. When the work has a result,
/// the command triggers another action with it, and `update(_:with:)` puts it into state:
///
/// ```swift
/// case .loadTapped:
///     state.isLoading = true
///     return .run { trigger in
///         let number = await api.fetchNumber()
///         await trigger(.numberLoaded(number))
///     }
///
/// case .numberLoaded(let number):
///     state.isLoading = false
///     state.number = number
///     return .none
/// ```
public struct Command<Action> {
    let operation: (@Sendable (Trigger<Action>) async -> Void)?

    /// No work to do.
    public static var none: Self {
        Self(operation: nil)
    }

    /// Runs `operation` in the background. Use the `trigger` it receives to send results back.
    public static func run(_ operation: @escaping @Sendable (Trigger<Action>) async -> Void) -> Self {
        Self(operation: operation)
    }
}

/// Handed to a command so it can trigger actions back on the provider.
///
/// Call it like a function: `await trigger(.numberLoaded(42))`. It hops to the main actor, where
/// the provider runs `update(_:with:)`.
@MainActor
public struct Trigger<Action>: Sendable {
    let trigger: @MainActor @Sendable (Action) -> Void

    public func callAsFunction(_ action: Action) {
        trigger(action)
    }
}
