import Foundation

/// ประวัติ Undo/Redo แบบทั่วไป (จำกัดจำนวนขั้น)
struct EditHistory<State> {
    private(set) var undoStack: [State] = []
    private(set) var redoStack: [State] = []
    let limit: Int

    init(limit: Int = 100) { self.limit = max(limit, 1) }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// บันทึกสถานะ "ก่อนแก้" (ล้าง redo)
    mutating func record(_ state: State) {
        undoStack.append(state)
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        redoStack.removeAll()
    }

    mutating func undo(current: State) -> State? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    mutating func redo(current: State) -> State? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    mutating func removeAll() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
