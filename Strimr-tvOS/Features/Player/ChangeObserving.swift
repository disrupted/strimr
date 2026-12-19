import Foundation

@MainActor
protocol ChangeObserving: AnyObject {}

extension ChangeObserving {
    /// Calls `perform` when the value changes, like SwiftUI's `onChange`, until the returned task is cancelled.
    func observeChanges<Value: Equatable & Sendable>(
        initial: Bool = false,
        of value: @escaping @MainActor (Self) -> Value,
        perform: @escaping @MainActor (Self, Value) -> Void,
    ) -> Task<Void, Never> {
        let values = Observations { @MainActor [weak self] in self.map(value) }
        return Task { [weak self] in
            var previous: Value?
            var isFirst = true
            for await current in values {
                guard let self, let current else { return }
                if isFirst ? initial : previous != current {
                    perform(self, current)
                }
                previous = current
                isFirst = false
            }
        }
    }
}
