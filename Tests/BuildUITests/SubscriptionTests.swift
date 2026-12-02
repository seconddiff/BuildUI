import Testing
import BuildUI
import BuildUITesting

/// A source of events that lasts as long as someone listens, such as a chat connection.
struct MessageClient: DependencyKey {
    var messages: @Sendable () -> AsyncStream<String>

    static let liveValue = MessageClient(messages: { AsyncStream { _ in } })
    static let testValue = MessageClient(messages: { AsyncStream { $0.finish() } })
}

/// Listens to messages for as long as the screen is open.
struct Inbox: Updater {
    struct State: DefaultStateEquatable {
        var messages: [String] = []
    }

    enum Action: Equatable {
        case appeared
        case messageReceived(String)
    }

    @Dependency(MessageClient.self) var messageClient

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .listen(to: messageClient.messages(), onEach: Action.messageReceived)
                .cancellable(id: "messages", cancelInFlight: true)
        case .messageReceived(let message):
            state.messages.append(message)
            return .none
        }
    }
}

@MainActor
struct SubscriptionTests {
    @Test func receivesEveryMessage() async {
        let (messages, send) = AsyncStream<String>.makeStream()
        let model = TestViewModel(of: Inbox()) {
            $0[MessageClient.self] = MessageClient(messages: { messages })
        }

        await model.trigger(.appeared)
        send.yield("Hi")
        await model.receive(.messageReceived("Hi")) { $0.messages = ["Hi"] }
        send.yield("How are you?")
        await model.receive(.messageReceived("How are you?")) { $0.messages = ["Hi", "How are you?"] }

        send.finish()   // the connection closes, so the subscription ends
        await model.finish()
    }

    @Test func closingTheScreenStopsTheSubscription() async {
        let (stopped, reportStopped) = AsyncStream<Void>.makeStream()
        var model: ViewModelOf<Inbox>? = ViewModel(of: Inbox(), withDependencies: {
            $0[MessageClient.self] = MessageClient(messages: {
                AsyncStream { continuation in
                    continuation.onTermination = { _ in reportStopped.yield() }
                }
            })
        })

        model?.trigger(.appeared)
        await Task.yield()   // let the subscription start
        model = nil       // the screen closes

        var iterator = stopped.makeAsyncIterator()
        await iterator.next()   // returns only once the stream was stopped
    }

    @Test func appearingAgainDoesNotSubscribeTwice() async {
        let (subscriptions, countSubscription) = AsyncStream<Void>.makeStream()
        let (stopped, reportStopped) = AsyncStream<Void>.makeStream()
        let model = ViewModel(of: Inbox(), withDependencies: {
            $0[MessageClient.self] = MessageClient(messages: {
                countSubscription.yield()
                return AsyncStream { continuation in
                    continuation.onTermination = { _ in reportStopped.yield() }
                }
            })
        })

        model.trigger(.appeared)
        var subscriptionIterator = subscriptions.makeAsyncIterator()
        await subscriptionIterator.next()   // first subscription started

        model.trigger(.appeared)         // e.g. coming back from a pushed screen
        var stoppedIterator = stopped.makeAsyncIterator()
        await stoppedIterator.next()        // the first one was stopped…
        await subscriptionIterator.next()   // …and replaced by a second one
    }
}
