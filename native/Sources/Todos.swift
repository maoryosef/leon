import Foundation

struct Todo: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var text: String
    var done = false
    var items: [Todo] = []

    var doneItems: Int { items.filter(\.done).count }
}

struct TodoLine: Identifiable, Equatable {
    let todo: Todo
    let parent: String?
    var id: String { todo.id }
}

extension [Todo] {
    var current: Todo? { first { !$0.done } }

    /// A to-do with sub-items counts as its sub-items, not as one more.
    var progress: (done: Int, total: Int) {
        reduce((0, 0)) { sum, todo in
            let size = Swift.max(todo.items.count, 1)
            return (sum.0 + (todo.done ? size : todo.doneItems), sum.1 + size)
        }
    }

    /// The rows on screen: every open to-do, plus the sub-items of the current
    /// one and of those the user opened.
    func lines(open: Set<String>) -> [TodoLine] {
        filter { !$0.done }.flatMap { todo in
            [TodoLine(todo: todo, parent: nil)] + (todo.id == current?.id || open.contains(todo.id)
                ? todo.items.map { TodoLine(todo: $0, parent: todo.id) } : [])
        }
    }

    /// False when the text is blank or the parent is not a top-level to-do.
    @discardableResult mutating func add(_ text: String, to parent: String? = nil) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard let parent else {
            append(Todo(text: text))
            return true
        }
        guard let index = firstIndex(where: { $0.id == parent }) else { return false }
        self[index].items.append(Todo(text: text))
        return true
    }

    @discardableResult mutating func update(_ id: String, _ change: (inout Todo) -> Void) -> Bool {
        for index in indices {
            if self[index].id == id {
                change(&self[index])
                return true
            }
            let ticked = self[index].doneItems
            if self[index].items.update(id, change) {
                if self[index].doneItems < ticked {
                    self[index].done = false
                } else if self[index].doneItems > ticked, self[index].items.allSatisfy(\.done) {
                    self[index].done = true
                }
                return true
            }
        }
        return false
    }

    /// False when the text is blank, and the old name stays.
    @discardableResult mutating func rename(_ id: String, to text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && update(id) { $0.text = text }
    }

    mutating func remove(_ id: String) {
        removeAll { $0.id == id }
        for index in indices { self[index].items.removeAll { $0.id == id } }
    }

    /// Ticked to-dos are listed apart, so a to-do swaps with the nearest one
    /// that is ticked or unticked alike. Sub-items are listed together.
    mutating func step(_ id: String, by offset: Int) {
        guard let from = firstIndex(where: { $0.id == id }) else {
            for index in indices {
                guard let from = self[index].items.firstIndex(where: { $0.id == id }) else { continue }
                if self[index].items.indices.contains(from + offset) { self[index].items.swapAt(from, from + offset) }
            }
            return
        }
        let to = offset < 0
            ? self[..<from].lastIndex { $0.done == self[from].done }
            : self[(from + 1)...].firstIndex { $0.done == self[from].done }
        if let to { swapAt(from, to) }
    }

    /// Drops a row between two rows on screen. A to-do that has sub-items
    /// stays at the top level, and a top-level drop inside a group lands after
    /// it. A ticked sub-item stays a sub-item: as a to-do it would leave the
    /// list in the middle of the drag.
    mutating func drop(_ id: String, after: TodoLine?, before: TodoLine?, nested: Bool) {
        guard let todo = lookup(id), after != nil || !todo.done else { return }
        remove(id)
        if nested || todo.done, let after, todo.items.isEmpty, let parent = firstIndex(where: { $0.id == after.parent ?? after.id }) {
            let siblings = self[parent].items
            let index = siblings.firstIndex { $0.id == after.id }.map { $0 + 1 }
                ?? (before?.parent == after.id ? 0 : siblings.count)
            self[parent].items.insert(todo, at: index)
        } else if let before, let next = firstIndex(where: { $0.id == before.parent ?? before.id }) {
            insert(todo, at: before.parent == nil ? next : next + 1)
        } else {
            append(todo)
        }
    }

    func lookup(_ id: String) -> Todo? {
        first { $0.id == id } ?? lazy.compactMap { $0.items.first { $0.id == id } }.first
    }
}

func todoSelfTest() {
    func outline(_ todos: [Todo], open: Set<String> = []) -> String {
        todos.lines(open: open).map { ($0.parent == nil ? "" : "-") + $0.todo.text }.joined(separator: " ")
    }
    func id(_ text: String, _ todos: [Todo]) -> String {
        (todos + todos.flatMap(\.items)).first { $0.text == text }?.id ?? ""
    }

    var todos: [Todo] = []
    precondition(!todos.add("  "), "a blank to-do is refused")
    for text in ["ship", " demo ", "passport"] { todos.add(text) }
    for text in ["migrate", "review"] { todos.add(text, to: id("ship", todos)) }
    todos.add("video", to: id("demo", todos))
    precondition(!todos.add("deep", to: id("review", todos)), "a sub-item has no sub-items")
    precondition(outline(todos) == "ship -migrate -review demo passport", "only the current to-do shows its sub-items")
    precondition(outline(todos, open: [id("demo", todos)]) == "ship -migrate -review demo -video passport", "an opened one shows them too")

    var ticked = todos
    ticked.update(id("ship", ticked)) { $0.done = true }
    precondition(outline(ticked) == "demo -video passport", "the next to-do becomes current when one is ticked")
    ticked.step(id("passport", ticked), by: -1)
    ticked.step(id("passport", ticked), by: -1)
    ticked.update(id("ship", ticked)) { $0.done = false }
    precondition(outline(ticked) == "ship -migrate -review passport demo", "moving skips ticked to-dos")

    todos.update(id("migrate", todos)) { $0.done = true }
    todos.step(id("review", todos), by: -1)
    precondition(outline(todos) == "ship -review -migrate demo passport", "a sub-item moves past a ticked one")

    var finished = todos
    finished.update(id("review", finished)) { $0.done = true }
    precondition(outline(finished) == "demo -video passport", "ticking the last open sub-item ticks its to-do")
    finished.update(id("ship", finished)) { $0.done = false }
    finished.rename(id("review", finished), to: "check")
    precondition(outline(finished) == "ship -check -migrate demo passport", "an unticked to-do stays open when a sub-item is renamed")
    finished.update(id("ship", finished)) { $0.done = true }
    finished.update(id("check", finished)) { $0.done = false }
    precondition(outline(finished) == "ship -check -migrate demo passport", "unticking a sub-item unticks its to-do")

    todos.remove(id("review", todos))
    precondition(outline(todos) == "ship -migrate demo passport", "a sub-item can be deleted")

    var renamed = todos
    precondition(renamed.rename(id("migrate", renamed), to: " move data "), "a sub-item can be renamed")
    precondition(!renamed.rename(id("demo", renamed), to: "  "), "a blank name is refused")
    precondition(outline(renamed) == "ship -move data demo passport", "and the old name stays")

    precondition(todos.progress == (1, 3), "a to-do counts as its sub-items, or as one without them")
    var further = todos
    further.update(id("demo", further)) { $0.done = true }
    precondition(further.progress == (2, 3), "a ticked to-do counts all its sub-items as done")

    func dropped(_ text: String, below: String?, nested: Bool, open: Set<String> = []) -> String {
        var copy = todos
        let moving = id(text, copy)
        let rest = copy.lines(open: open).filter { $0.id != moving && $0.parent != moving }
        let after = rest.firstIndex { $0.todo.text == below }
        let next = after.map { $0 + 1 } ?? 0
        copy.drop(moving, after: after.map { rest[$0] }, before: next < rest.count ? rest[next] : nil, nested: nested)
        return outline(copy, open: Set(copy.map(\.id)))
    }
    precondition(dropped("passport", below: nil, nested: false) == "passport ship -migrate demo -video", "a drop on top makes it current")
    precondition(dropped("ship", below: "passport", nested: false) == "demo -video passport ship -migrate", "sub-items move along")
    precondition(dropped("passport", below: "ship", nested: true) == "ship -passport -migrate demo -video", "a drop to the right nests")
    precondition(dropped("passport", below: "demo", nested: true) == "ship -migrate demo -video -passport", "a drop on a closed to-do goes last")
    precondition(dropped("video", below: "ship", nested: false) == "ship -migrate video demo passport", "a sub-item can leave its to-do")
    precondition(dropped("migrate", below: "demo", nested: false) == "ship demo -video -migrate passport", "a ticked sub-item stays a sub-item")
    precondition(dropped("migrate", below: nil, nested: false) == "ship -migrate demo -video passport", "and never becomes the current to-do")
    precondition(dropped("demo", below: "ship", nested: true) == "ship -migrate demo -video passport", "a to-do with sub-items does not nest")
}
