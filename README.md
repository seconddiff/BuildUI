# BuildUI

A small, unidirectional architecture for SwiftUI, inspired by The Composable Architecture.

```swift
struct Counter: Updater {
    struct State: DefaultStateEquatable { var count = 0 }
    enum Action { case incrementTapped, decrementTapped }

    func update(_ state: inout State, with action: Action) -> Command<Action> {
        switch action {
        case .incrementTapped:
            state.count += 1
            return .none
        case .decrementTapped:
            state.count -= 1
            return .none
        }
    }
}

struct CounterView: View {
    @State var provider: ViewStateProviderOf<Counter>

    var body: some View {
        Text("\(provider.count)")
        Button("+") { provider.trigger(.incrementTapped) }
    }
}

CounterView(provider: ViewStateProvider(of: Counter()))
CounterView(provider: ViewStateProvider(of: Counter(), initialState: .init(count: 99)))  // e.g. previews
```

- **`Updater`**: a screen's `State`, its `Action`s, and `update(_:with:)`, the only place state changes.
- **`Command`**: async work returned by `update(_:with:)`. `.run { trigger in … }` does the work and triggers an action with the result. Give it an ID with `.cancellable(id:cancelInFlight:)` and stop it with `.cancel(id:)`. A screen's commands are cancelled when its provider is freed, except those marked `.keepsRunningAfterClose()`, such as saving or uploading.
- **`DefaultStateEquatable`**: conform `State` to it when the screen can start empty, so `initialState` can be left out. It is `Equatable & DefaultInitializable`.
- **`ViewStateProvider`**: holds the state, runs the updater. Views read state and `trigger` actions; async code uses `triggerAndWait`.
- **`binding(_:onChange:)`**: a `Binding` for controls that reads state and triggers an action on change: `TextField("Name", text: provider.binding(\.name, onChange: Profile.Action.nameChanged))`.
