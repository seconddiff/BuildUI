import BuildUI
import BuildUITesting
import Foundation
import Testing

/// Declared like a contracts module would: no live value.
struct WeatherClient: DependencyInterface {
    var forecast: @Sendable () async -> String
    static let testValue = WeatherClient(forecast: { "test" })
    static let previewValue = WeatherClient(forecast: { "preview" })
}

/// The implementation module's part, kept apart as it would be in another module.
extension WeatherClient: DependencyKey {
    static let liveValue = WeatherClient(forecast: { "live" })
}

/// A dependency nobody implemented.
struct UnimplementedClient: DependencyInterface {
    var value: Int
    static let testValue = UnimplementedClient(value: 0)
}

struct Weather: Updater {
    struct State: DefaultStateEquatable { var forecast = "" }
    enum Action: Equatable { case appeared, loaded(String) }
    @Dependency(WeatherClient.self) var weather

    func update(_ state: inout State, with action: Action) -> Command<Self> {
        switch action {
        case .appeared:
            return .run { [weather] trigger in await trigger(.loaded(await weather.forecast())) }
        case .loaded(let forecast):
            state.forecast = forecast
            return .none
        }
    }
}

@MainActor
struct DependencyInterfaceTests {
    @Test func theAppGetsTheImplementationsLiveValue() async {
        let values = DependencyValues(context: .live)
        #expect(await values[WeatherClient.self].forecast() == "live")
    }

    @Test func previewsGetThePreviewValue() async {
        let values = DependencyValues(context: .preview)
        #expect(await values[WeatherClient.self].forecast() == "preview")
    }

    @Test func previewsNeverNeedAnImplementation() {
        let values = DependencyValues(context: .preview)
        #expect(values[UnimplementedClient.self].value == 0)
    }

    @Test func aReplacementWinsEverywhere() async {
        var values = DependencyValues(context: .live)
        values[UnimplementedClient.self] = UnimplementedClient(value: 7)
        #expect(values[UnimplementedClient.self].value == 7)
    }

    @Test func updatersReadItAndTestsReplaceIt() async {
        let model = TestViewModel(of: Weather()) {
            $0[WeatherClient.self] = WeatherClient(forecast: { "sunny" })
        }
        await model.trigger(.appeared)
        await model.receive(.loaded("sunny")) { $0.forecast = "sunny" }
        await model.finish()
    }

    @Test func aViewModelGetsTheLiveValue() async {
        let model = ViewModel(of: Weather())
        await model.triggerAndWait(.appeared)
        #expect(model.forecast == "live")
    }

    @Test func theAppStopsWhenNoModuleImplementsIt() async {
        let result = await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            _ = DependencyValues(context: .live)[UnimplementedClient.self]
        }
        let message = String(decoding: result?.standardErrorContent ?? [], as: UTF8.self)
        #expect(message.contains("UnimplementedClient has no live value."))
        #expect(message.contains("extension BuildUITests.UnimplementedClient: DependencyKey"))
    }
}
