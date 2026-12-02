import Foundation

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
///     return .run { [audioClient] _ in await audioClient.play(url) }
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

    /// The value Xcode Previews use. Optional: it is `testValue` unless you give it sample data
    /// that looks good on screen.
    ///
    /// ```swift
    /// static let previewValue = QuizClient(save: { _ in
    ///     try? await Task.sleep(for: .seconds(1))   // shows the saving state for a moment
    ///     return 7
    /// })
    /// ```
    static var previewValue: Self { get }
}

extension DependencyKey {
    public static var previewValue: Self { testValue }
}

/// Reads a dependency in an updater.
///
/// ```swift
/// struct Quiz: Updater {
///     @Dependency(QuizClient.self) var quizClient
///
///     func update(_ state: inout State, with action: Action) -> Command<Self> {
///         switch action {
///         case .saveTapped:
///             let answer = state.answer
///             return .run { [quizClient] trigger in
///                 let quizID = await quizClient.save(answer)
///                 await trigger(.saved(quizID: quizID))
///             }
///         …
///         }
///     }
/// }
/// ```
///
/// Updaters run on the main actor and commands run off it, so capture the dependencies a command
/// uses, as `[quizClient]` does above. Without it, a dependency used without `await` inside
/// `.run` does not compile.
///
/// The value comes from the provider running the updater: `liveValue` in the app, `previewValue`
/// in Xcode Previews, or whatever a test or `withDependencies` put in its place.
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
/// ViewStateProvider(of: Quiz(), withDependencies: { $0[QuizClient.self] = .previewValue })
/// TestViewStateProvider(of: Quiz()) { $0[QuizClient.self] = QuizClient(save: { _ in 7 }) }
/// ```
public struct DependencyValues: Sendable {
    /// The values for the code running now. Each provider sets its own while it runs its updater
    /// and its commands, so overrides never leak from one provider, or one test, to another.
    @TaskLocal package static var current = DependencyValues()

    /// Where the code is running, which decides the value of a dependency nobody replaced.
    package enum Context: Sendable {
        /// The app: `liveValue`.
        case live
        /// Xcode Previews: `previewValue`.
        case preview
        /// A `TestViewStateProvider`: fails the test, then uses `testValue`.
        case test(reportMissingOverride: @Sendable (String) -> Void)
    }

    private var overrides: [ObjectIdentifier: any Sendable] = [:]
    private let context: Context

    /// Xcode sets this environment variable while it runs previews.
    private static let isRunningForPreviews =
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

    public init() {
        self.init(context: Self.isRunningForPreviews ? .preview : .live)
    }

    package init(context: Context) {
        self.context = context
    }

    package static func testing(reportMissingOverride: @escaping @Sendable (String) -> Void) -> Self {
        DependencyValues(context: .test(reportMissingOverride: reportMissingOverride))
    }

    /// A dependency's name for messages: the full name, such as `Feature.Client`, or the short one
    /// for private and local types, whose full name cannot be written in code.
    package static func name(of key: Any.Type) -> String {
        let fullName = String(reflecting: key)
        return fullName.contains("(unknown context") ? String(describing: key) : fullName
    }

    /// The value of a dependency: the replacement if there is one, otherwise the value for where
    /// the code runs: `liveValue` in the app, `previewValue` in Xcode Previews, and in a test,
    /// `testValue` after failing the test.
    public subscript<Key: DependencyKey>(key: Key.Type) -> Key {
        get {
            if let value = overrides[ObjectIdentifier(key)] as? Key {
                return value
            }
            switch context {
            case .live:
                return Key.liveValue
            case .preview:
                return Key.previewValue
            case .test(let reportMissingOverride):
                reportMissingOverride(Self.name(of: Key.self))
                return Key.testValue
            }
        }
        set {
            overrides[ObjectIdentifier(key)] = newValue
        }
    }
}
