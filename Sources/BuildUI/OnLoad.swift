import SwiftUI

extension View {
    /// Runs `action` once, the first time this view appears.
    ///
    /// Use it to start what should last as long as the screen, such as a first load or a
    /// subscription:
    ///
    /// ```swift
    /// .onLoad { provider.trigger(.appeared) }
    /// ```
    ///
    /// How it differs when the view appears again, after a pushed screen is popped:
    /// - `.onAppear` runs on every appearance.
    /// - `.task` is cancelled when the view disappears and runs again when it comes back: use it
    ///   for work that should only run while the screen is visible.
    /// - `.onLoad` runs only the first time.
    ///
    /// "Once" lasts as long as the view's identity: a view removed and inserted again, by an `if`
    /// or a changed `.id`, is a new view and loads again.
    public func onLoad(perform action: @escaping () -> Void) -> some View {
        modifier(OnLoadModifier(action: action))
    }
}

private struct OnLoadModifier: ViewModifier {
    let action: () -> Void

    /// Lives as long as the view's identity, so it survives disappearing and appearing again.
    @State private var didLoad = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !didLoad else { return }
            didLoad = true
            action()
        }
    }
}
