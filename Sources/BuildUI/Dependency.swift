/// A type that can be used as a dependency with `@Dependency`.
///
/// The type is its own key: give it the value the app uses, and a harmless value for tests.
/// Updaters can then read it without anyone passing it in.
///
/// ```swift
/// struct QuizClient: DependencyKey {
///     var save: @Sendable (Int) async -> Int
///
///     static let liveValue = QuizClient(save: { answer in await API.save(answer) })
///     static let testValue = QuizClient(save: { _ in 0 })
/// }
/// ```
///
/// ## One value, shared by every screen
///
/// Declare `liveValue` with `static let`: it is created once, the first time it is used, and every
/// screen shares it. That is what dependencies are for: reaching the outside world, such as an
/// API, a database or analytics. Avoid a computed `static var liveValue`, which creates a new value
/// on every read.
///
/// A screen's own data, such as a draft or a cache, belongs in its `State`, where the view and the
/// tests can see it. A resource that should live only as long as a screen, such as an audio player
/// or a connection, is created by a shared client inside a command, which the screen's
/// cancellation then ends:
///
/// ```swift
/// struct AudioClient: DependencyKey {
///     var play: @Sendable (URL) async -> Void   // creates a player, stops it when cancelled
///     static let liveValue = AudioClient(play: { url in … })
///     static let testValue = AudioClient(play: { _ in })
/// }
///
/// case .playTapped:
///     return .run { _ in await audioClient.play(url) }
///         .cancellable(id: "audio", cancelInFlight: true)
/// ```
public protocol DependencyKey: Sendable {
    /// The value the app uses.
    static var liveValue: Self { get }

    /// A value that does nothing real, such as returning a fixed result.
    ///
    /// Tests replace the dependencies they use. When a test forgets one, it fails, and this value
    /// runs in its place, so a test never reaches a live service.
    static var testValue: Self { get }
}

/// Reads a dependency in an updater.
///
/// ```swift
/// struct Quiz: Updater {
///     @Dependency(QuizClient.self) var quizClient
///
///     func update(_ state: inout State, with action: Action) -> Command<Self> {
///         case .saveTapped:
///             let answer = state.answer
///             return .run { trigger in
///                 let quizID = await quizClient.save(answer)
///                 await trigger(.saved(quizID: quizID))
///             }
///     }
/// }
/// ```
///
/// The value comes from the provider running the updater: the live value in the app, or the one
/// a test or preview put in its place.
@propertyWrapper
public struct Dependency<Value: DependencyKey>: Sendable {
    public init(_ key: Value.Type) {}

    public var wrappedValue: Value {
        DependencyValues.current[Value.self]
    }
}

/// The dependencies a provider runs its updater and commands with.
///
/// Change them when creating a provider, to replace a live value in a preview or test:
///
/// ```swift
/// ViewStateProvider(of: Quiz(), withDependencies: { $0[QuizClient.self] = .preview })
/// TestViewStateProvider(of: Quiz()) { $0[QuizClient.self] = QuizClient(save: { _ in 7 }) }
/// ```
public struct DependencyValues: Sendable {
    /// The values for the code running now. Each provider sets its own while it runs its updater
    /// and its commands, so overrides never leak from one provider, or one test, to another.
    @TaskLocal static var current = DependencyValues()

    private var overrides: [ObjectIdentifier: any Sendable] = [:]

    /// Set by `TestViewStateProvider`: called when a dependency is used that the test did not
    /// override, so the test fails instead of quietly using the live value.
    private var reportMissingOverride: (@Sendable (String) -> Void)?

    public init() {}

    package static func testing(reportMissingOverride: @escaping @Sendable (String) -> Void) -> Self {
        var values = DependencyValues()
        values.reportMissingOverride = reportMissingOverride
        return values
    }

    /// The value of a dependency: the replacement if there is one, otherwise the live value, or
    /// in a test, `testValue` after failing the test.
    public subscript<Key: DependencyKey>(key: Key.Type) -> Key {
        get {
            if let value = overrides[ObjectIdentifier(key)] as? Key {
                return value
            }
            if let reportMissingOverride {
                reportMissingOverride(String(describing: Key.self))
                return Key.testValue
            }
            return Key.liveValue
        }
        set {
            overrides[ObjectIdentifier(key)] = newValue
        }
    }
}
