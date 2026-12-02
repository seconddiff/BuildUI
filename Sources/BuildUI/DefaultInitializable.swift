/// A type that can be created with no arguments.
///
/// Conform a screen's `State` to it when the screen can start from an empty state. The provider
/// then no longer needs an `initialState`:
///
/// ```swift
/// struct State: Equatable, DefaultInitializable {
///     var count = 0
/// }
///
/// ViewStateProvider(of: Counter())                                   // starts from State()
/// ViewStateProvider(of: Counter(), initialState: .init(count: 99))   // still possible
/// ```
///
/// A struct whose properties all have default values already has `init()`, so conforming
/// needs no code. Leave it off a `State` that needs data to start, such as an ID: that screen
/// passes `initialState` instead.
public protocol DefaultInitializable {
    init()
}

/// A screen state that starts empty and can be compared: `Equatable` and `DefaultInitializable`.
///
/// ```swift
/// struct State: DefaultStateEquatable {
///     var count = 0
/// }
///
/// ViewStateProvider(of: Counter())   // starts from State()
/// ```
///
/// A state that needs data to start, such as an ID, conforms to plain `Equatable` and is passed in
/// with `initialState:`.
public typealias DefaultStateEquatable = Equatable & DefaultInitializable
