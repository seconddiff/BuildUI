import Testing
import BuildUI

@MainActor
struct PreviewTests {
    /// Creates a provider the way it is created inside Xcode Previews.
    private func previewProvider() -> ViewStateProviderOf<Welcome> {
        DependencyValues.$current.withValue(DependencyValues(context: .preview)) {
            ViewStateProvider(of: Welcome())
        }
    }

    @Test func previewsUsePreviewValue() async {
        let provider = previewProvider()
        await provider.triggerAndWait(.welcomeTapped(name: "Ann"))
        #expect(provider.message == "Preview hello, Ann!")
    }

    @Test func previewValueIsTestValueWhenNotGiven() {
        let provider = previewProvider()
        provider.trigger(.appeared)
        #expect(provider.visitID == 0)   // IDGenerator.testValue
    }

    @Test func withDependenciesStillWinsInPreviews() async {
        let provider = DependencyValues.$current.withValue(DependencyValues(context: .preview)) {
            ViewStateProvider(of: Welcome(), withDependencies: {
                $0[Greeter.self] = Greeter(greet: { "Custom \($0)" })
            })
        }
        await provider.triggerAndWait(.welcomeTapped(name: "Ann"))
        #expect(provider.message == "Custom Ann")
    }

    @Test func frozenStatesNeedNoExtraType() {
        // A preview of one particular state is just an initial state.
        let provider = ViewStateProvider(of: Welcome(), initialState: .init(visitID: 3, message: "Hi"))
        #expect(provider.state == Welcome.State(visitID: 3, message: "Hi"))
    }
}
