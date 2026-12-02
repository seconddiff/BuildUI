import Testing
import BuildUI

/// A profile form with a text field, a toggle and a dismissible error alert.
struct Profile: Updater {
    struct State: DefaultStateEquatable {
        var name = ""
        var isSubscribed = false
        var isShowingError = true
    }

    enum Action {
        case nameChanged(String)
        case subscribedToggled(Bool)
        case errorDismissed
    }

    func update(_ state: inout State, with action: Action) -> Command<Action> {
        switch action {
        case .nameChanged(let name):
            // The updater can adjust what the user typed.
            state.name = String(name.prefix(5))
            return .none
        case .subscribedToggled(let isOn):
            state.isSubscribed = isOn
            return .none
        case .errorDismissed:
            state.isShowingError = false
            return .none
        }
    }
}

@MainActor
struct BindingTests {
    @Test func bindingReadsState() {
        let provider = ViewStateProvider(of: Profile(), initialState: .init(name: "Ann"))
        let name = provider.binding(\.name, onChange: Profile.Action.nameChanged)
        #expect(name.wrappedValue == "Ann")
    }

    @Test func writingTriggersTheActionAndUpdatesStateStraightAway() {
        let provider = ViewStateProvider(of: Profile())
        let isSubscribed = provider.binding(\.isSubscribed, onChange: Profile.Action.subscribedToggled)

        isSubscribed.wrappedValue = true

        #expect(provider.isSubscribed)
        #expect(isSubscribed.wrappedValue)
    }

    @Test func theUpdaterDecidesWhatIsStored() {
        let provider = ViewStateProvider(of: Profile())
        let name = provider.binding(\.name, onChange: Profile.Action.nameChanged)

        name.wrappedValue = "Alexander"

        #expect(provider.name == "Alexa")
    }

    @Test func fixedActionIgnoresTheNewValue() {
        let provider = ViewStateProvider(of: Profile())
        let isShowingError = provider.binding(\.isShowingError, onChange: .errorDismissed)

        isShowingError.wrappedValue = false

        #expect(provider.isShowingError == false)
    }

    @Test func aClosureCanAdjustTheValueFirst() {
        let provider = ViewStateProvider(of: Profile())
        let name = provider.binding(\.name, onChange: { .nameChanged($0.uppercased()) })

        name.wrappedValue = "ann"

        #expect(provider.name == "ANN")
    }
}
