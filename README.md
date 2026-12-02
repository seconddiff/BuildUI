# BuildUI

A small, unidirectional architecture for SwiftUI, inspired by The Composable Architecture.

```swift
struct Counter: Updater {
    struct State: Equatable { var count = 0 }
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
    @State var provider = ViewStateProvider(initialState: Counter.State(), updater: Counter())

    var body: some View {
        Text("\(provider.count)")
        Button("+") { provider.trigger(.incrementTapped) }
    }
}
```

- **`Updater`**: a screen's `State`, its `Action`s, and `update(_:with:)`, the only place state changes.
- **`Command`**: async work returned by `update(_:with:)`. `.run { trigger in … }` does the work and triggers an action with the result.
- **`ViewStateProvider`**: holds the state, runs the updater. Views read state and `trigger` actions; async code uses `triggerAndWait`.
