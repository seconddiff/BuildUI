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

    func update(_ state: inout State, with action: Action) -> Command<Self> {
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
        let model = ViewModel(of: Profile(), initialState: .init(name: "Ann"))
        let name = model.binding(\.name, onChange: Profile.Action.nameChanged)
        #expect(name.wrappedValue == "Ann")
    }

    @Test func writingTriggersTheActionAndUpdatesStateStraightAway() {
        let model = ViewModel(of: Profile())
        let isSubscribed = model.binding(\.isSubscribed, onChange: Profile.Action.subscribedToggled)

        isSubscribed.wrappedValue = true

        #expect(model.isSubscribed)
        #expect(isSubscribed.wrappedValue)
    }

    @Test func theUpdaterDecidesWhatIsStored() {
        let model = ViewModel(of: Profile())
        let name = model.binding(\.name, onChange: Profile.Action.nameChanged)

        name.wrappedValue = "Alexander"

        #expect(model.name == "Alexa")
    }

    @Test func fixedActionIgnoresTheNewValue() {
        let model = ViewModel(of: Profile())
        let isShowingError = model.binding(\.isShowingError, onChange: .errorDismissed)

        isShowingError.wrappedValue = false

        #expect(model.isShowingError == false)
    }

    @Test func aClosureCanAdjustTheValueFirst() {
        let model = ViewModel(of: Profile())
        let name = model.binding(\.name, onChange: { .nameChanged($0.uppercased()) })

        name.wrappedValue = "ann"

        #expect(model.name == "ANN")
    }
}
