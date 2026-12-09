// Run with swiftc together with QueuePreparationState.swift (output an executable).
import Foundation

@main
enum PreparationCheck {
    static func main() {
        var state = QueuePreparationState()
        let first = state.begin()!
        precondition(state.begin() == nil)
        state.cancel()
        let retry = state.begin()!
        precondition(!state.accepts(first))
        precondition(!state.finish(first))
        precondition(state.accepts(retry))
        precondition(state.finish(retry))
        precondition(!state.finish(retry))
    }
}
