import SwiftUI

extension ViewStateProvider {
    /// A `Binding` for controls such as `TextField`, `Toggle`, `Slider` or `.sheet(isPresented:)`.
    ///
    /// It reads from `state`. When the control changes the value, it triggers the `onChange`
    /// action with the new value instead of writing it, so every change still goes through
    /// `update(_:with:)`. Pass the action's case directly:
    ///
    /// ```swift
    /// TextField("Name", text: provider.binding(\.name, onChange: Profile.Action.nameChanged))
    /// Toggle("Subscribe", isOn: provider.binding(\.isSubscribed, onChange: Profile.Action.subscribedToggled))
    /// ```
    ///
    /// A closure works too, when the value needs changing first:
    /// `onChange: { .nameChanged($0.trimmingCharacters(in: .whitespaces)) }`.
    public func binding<Value>(
        _ keyPath: KeyPath<U.State, Value>,
        onChange action: @escaping (Value) -> U.Action
    ) -> Binding<Value> {
        Binding(
            get: { self.state[keyPath: keyPath] },
            set: { newValue, transaction in
                // Keeps the control's animation, such as a sheet sliding away.
                withTransaction(transaction) {
                    self.trigger(action(newValue))
                }
            }
        )
    }

    /// A `Binding` that triggers the same action whatever the new value is.
    ///
    /// Use it where the system can only change the value one way, such as an alert or sheet the
    /// user dismisses:
    ///
    /// ```swift
    /// .alert("Error", isPresented: provider.binding(\.isShowingError, onChange: .errorDismissed)) { }
    /// .sheet(isPresented: provider.binding(\.isShowingHelp, onChange: .helpDismissed)) { HelpView() }
    /// ```
    public func binding<Value>(
        _ keyPath: KeyPath<U.State, Value>,
        onChange action: U.Action
    ) -> Binding<Value> {
        binding(keyPath, onChange: { _ in action })
    }
}
