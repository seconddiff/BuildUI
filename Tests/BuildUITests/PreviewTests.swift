import BuildUI
import Testing

@MainActor
struct PreviewTests {
    /// Creates a view model the way it is created inside Xcode Previews.
    private func previewModel() -> ViewModelOf<Welcome> {
        DependencyValues.$current.withValue(DependencyValues(context: .preview)) {
            ViewModel(of: Welcome())
        }
    }

    @Test func previewsUsePreviewValue() async {
        let model = previewModel()
        await model.triggerAndWait(.welcomeTapped(name: "Ann"))
        #expect(model.message == "Preview hello, Ann!")
    }

    @Test func previewValueIsTestValueWhenNotGiven() {
        let model = previewModel()
        model.trigger(.appeared)
        #expect(model.visitID == 0)   // IDGenerator.testValue
    }

    @Test func withDependenciesStillWinsInPreviews() async {
        let model = DependencyValues.$current.withValue(DependencyValues(context: .preview)) {
            ViewModel(of: Welcome(), withDependencies: {
                $0[Greeter.self] = Greeter(greet: { "Custom \($0)" })
            })
        }
        await model.triggerAndWait(.welcomeTapped(name: "Ann"))
        #expect(model.message == "Custom Ann")
    }

    @Test func frozenStatesNeedNoExtraType() {
        // A preview of one particular state is just an initial state.
        let model = ViewModel(of: Welcome(), initialState: .init(visitID: 3, message: "Hi"))
        #expect(model.state == Welcome.State(visitID: 3, message: "Hi"))
    }
}
