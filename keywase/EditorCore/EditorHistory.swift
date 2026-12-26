import Combine
import Foundation

/// One chronological history shared by media and graphics. UI and future
/// intent commands use the same operations and never invoke rendering directly.
@MainActor final class EditorHistory: ObservableObject {
    struct Entry {
        let undo: () -> Void
        let redo: () -> Void
    }
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    private var past: [Entry] = []
    private var future: [Entry] = []

    func record(undo: @escaping () -> Void, redo: @escaping () -> Void) {
        past.append(Entry(undo: undo, redo: redo))
        if past.count > 100 { past.removeFirst() }
        future.removeAll(); refresh()
    }
    func undo() {
        guard let entry = past.popLast() else { return }
        entry.undo(); future.append(entry); refresh()
    }
    func redo() {
        guard let entry = future.popLast() else { return }
        entry.redo(); past.append(entry); refresh()
    }
    func clear() { past.removeAll(); future.removeAll(); refresh() }
    private func refresh() { canUndo = !past.isEmpty; canRedo = !future.isEmpty }
}
