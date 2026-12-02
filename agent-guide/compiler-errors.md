# BuildUI: Compiler errors and their fixes

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

| Error | Fix |
|---|---|
| `main actor-isolated property 'api' cannot be accessed from outside of the actor` inside `.run` | capture it: `.run { [api] trigger in … }` |
| `main actor-isolated default value in a nonisolated context` on `static let liveValue` | mark the type it is built from `nonisolated` |
| `type 'X' does not conform to protocol 'Updater'` | make `update` exactly `func update(_ state: inout State, with action: Action) -> Command<Self>` |
| `mutable capture of 'inout' parameter 'state' is not allowed in concurrently-executing code` | copy what you need into a `let` before the command |
| `member 'titleChanged' expects argument of type 'String'` in `binding(_:onChange:)` | write `MyScreen.Action.titleChanged` |
| `instance method 'receive(_:timeout:sourceLocation:_:)' requires that 'X.Action' conform to 'Equatable'` | make `Action` (or `NavigationAction` for `receiveNavigation`) `Equatable` |
| `type 'Never' has no member 'previousScreen'` on `.navigate(to:)` | declare `enum NavigationAction` in the updater |
| `invalid conversion from throwing function … to non-throwing function type` on `.run` | handle errors inside: `do { … } catch { await trigger(.failed(…)) }`, or `try?` |
| `cannot infer type of closure parameter '_' without a type annotation` on `router.scope(…) { _ in }` | name the exit type: `{ (_: GearExit) in }` |
| `X has no live value.` when the app runs | the implementation module's `extension X: DependencyKey` is missing, or the app does not link that module |
| `main actor-isolated initializer … has different actor isolation` in an XCTest UI test target | set `SWIFT_DEFAULT_ACTOR_ISOLATION` to `nonisolated` for that target |
