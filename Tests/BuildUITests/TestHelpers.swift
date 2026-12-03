/// Waits until `condition` holds, checking every millisecond, for at most `timeout`. Returns as
/// soon as it holds, so it only takes long when a test is about to fail.
///
/// For tests of the real `ViewModel`, `Shared` and `Broadcast`, which deliver on their own tasks.
/// `TestViewModel` tests never need it.
@MainActor
func waitUntil(timeout: Duration = .seconds(2), _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now.advanced(by: timeout)
    while !condition(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(1))
    }
}

/// Holds whoever waits until it is opened, whether or not their task is cancelled: work that is
/// slow to stop, without waiting a real amount of time.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
