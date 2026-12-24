import SwiftUI

struct TodoWindow: View {
    @ObservedObject var model: AvatarModel
    @State private var open: Set<String> = []
    @State private var showDone = false
    @State private var newText = ""
    @State private var addingTo: String?
    @State private var dragged: (id: String, wasNested: Bool)?
    @State private var frames: [String: CGRect] = [:]
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        let lines = model.todos.lines(open: open)
        let done = model.todos.filter(\.done)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if lines.isEmpty { TodoBlank(allDone: !done.isEmpty) }
                        let rows = withField(lines)
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, line in
                            VStack(alignment: .leading, spacing: 1) {
                                if line.parent == nil, index > 0, rows[index - 1].parent ?? rows[index - 1].id == rows[0].id {
                                    Divider().padding(.vertical, 6)
                                    Text("Next").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 6)
                                }
                                if line.id != Self.fieldId {
                                    row(line, in: lines)
                                } else {
                                    TodoField(prompt: "Sub-item", staysOpen: true, model: model, commit: addSubItem) {
                                        addingTo = nil
                                    }
                                    .padding(.leading, 56)
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                        if !done.isEmpty { doneList(done) }
                    }
                    .padding(8)
                    .coordinateSpace(.named("todos"))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(minHeight: min(contentHeight, 100), maxHeight: contentHeight)
                .onChange(of: model.todos.count) { old, new in
                    if new > old, dragged == nil, let last = model.todos.last { proxy.scrollTo(last.id) }
                }
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundStyle(.secondary)
                TextField("Add a to-do", text: $newText)
                    .textFieldStyle(.plain)
                    .onSubmit { if model.todos.add(newText) { newText = "" } }
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            if !model.todos.isEmpty {
                Divider()
                TodoProgress(progress: model.todos.progress)
            }
        }
        .frame(width: 300)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .hitRegion("todos", model)
        .transition(.opacity)
    }

    private static let fieldId = "new sub-item"

    /// The field for a new sub-item is a row of its own: inside another row it
    /// would lose the keyboard each time that row stops being the last.
    private func withField(_ lines: [TodoLine]) -> [TodoLine] {
        guard let last = lines.lastIndex(where: { ($0.parent ?? $0.id) == addingTo }) else { return lines }
        var rows = lines
        rows.insert(TodoLine(todo: Todo(id: Self.fieldId, text: ""), parent: addingTo), at: last + 1)
        return rows
    }

    /// Reads `addingTo` when it runs: SwiftUI can keep an older closure.
    private func addSubItem(_ text: String) {
        if let addingTo { model.todos.add(text, to: addingTo) }
    }

    private func row(_ line: TodoLine, in lines: [TodoLine]) -> some View {
        TodoRow(
            line: line,
            isCurrent: line.id == lines[0].id,
            isOpen: open.contains(line.id),
            lifted: dragged?.id == line.id,
            model: model,
            toggleOpen: { withAnimation(.spring(duration: 0.25)) { if open.remove(line.id) == nil { open.insert(line.id) } } },
            addSubItem: {
                open.insert(line.id)
                addingTo = line.id
            }
        )
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("todos")) } action: { frames[line.id] = $0 }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("todos"))
            .onChanged { drag(line, to: $0, in: lines) }
            .onEnded { _ in dragged = nil })
    }

    /// The list reorders under the mouse, so the drop itself has nothing to do.
    private func drag(_ line: TodoLine, to value: DragGesture.Value, in lines: [TodoLine]) {
        let start = dragged ?? (line.id, line.parent != nil)
        dragged = start
        let others = lines.filter { $0.id != line.id && $0.parent != line.id }
        let next = others.firstIndex { (frames[$0.id]?.midY ?? 0) > value.location.y } ?? others.count
        let nested = start.wasNested ? value.translation.width > -18 : value.translation.width > 18
        var todos = model.todos
        todos.drop(
            line.id,
            after: next > 0 ? others[next - 1] : nil,
            before: next < others.count ? others[next] : nil,
            nested: nested
        )
        guard todos != model.todos else { return }
        withAnimation(.spring(duration: 0.25)) {
            model.todos = todos
            if let parent = todos.first(where: { $0.items.contains { $0.id == line.id } }) { open.insert(parent.id) }
        }
    }

    @ViewBuilder private func doneList(_ done: [Todo]) -> some View {
        HStack {
            Button { withAnimation(.spring(duration: 0.25)) { showDone.toggle() } } label: {
                Label("\(done.count) done", systemImage: showDone ? "chevron.down" : "chevron.right")
                    .contentShape(Rectangle())
            }
            Spacer()
            Button("Clear") { withAnimation(.spring(duration: 0.25)) { model.todos.removeAll(where: \.done) } }
                .help("Delete the ticked to-dos")
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.top, 8)
        if showDone {
            ForEach(done) { todo in
                HStack(spacing: 7) {
                    TodoCheck(todo: todo, model: model)
                    Text(todo.text).strikethrough().foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(.leading, 23)
                .padding(.vertical, 4)
            }
        }
    }
}

struct TodoRow: View {
    let line: TodoLine
    let isCurrent: Bool
    let isOpen: Bool
    let lifted: Bool
    @ObservedObject var model: AvatarModel
    let toggleOpen: () -> Void
    let addSubItem: () -> Void
    @State private var hovering = false
    @State private var renaming = false

    private var todo: Todo { line.todo }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if !isCurrent {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                        .opacity(hovering ? 1 : 0)
                        .accessibilityHidden(true)
                }
                TodoCheck(todo: todo, model: model)
                if renaming {
                    TodoField(prompt: "To-do", text: todo.text, model: model, commit: { model.todos.rename(todo.id, to: $0) }) { renaming = false }
                } else {
                    Text(todo.text)
                        .strikethrough(todo.done)
                        .foregroundStyle(todo.done ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("Double-click to rename")
                }
                Spacer(minLength: 0)
                if !todo.items.isEmpty { count }
                if line.parent == nil {
                    Button(action: addSubItem) { Image(systemName: "plus").contentShape(Rectangle().inset(by: -5)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .opacity(hovering ? 1 : 0)
                        .help("Add a sub-item")
                        .accessibilityLabel("Add a sub-item to \(todo.text)")
                }
            }
            .font(isCurrent ? .title3.weight(.semibold) : .callout)
            if !todo.items.isEmpty { bar }
        }
        .padding(.vertical, isCurrent ? 6 : 4)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 7)
                .fill(lifted ? AnyShapeStyle(.background) : AnyShapeStyle(.primary.opacity(hovering && !isCurrent ? 0.07 : 0)))
                .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: 6, y: 3)
        }
        .padding(.leading, line.parent == nil ? 0 : 23)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            model.onSecondClick = { renaming = true }
            if !isCurrent, !todo.items.isEmpty { toggleOpen() }
        }
        .contextMenu {
            Button("Rename") { renaming = true }
            if line.parent == nil { Button("Add a sub-item") { addSubItem() } }
            Button("Delete") { withAnimation(.spring(duration: 0.25)) { model.todos.remove(todo.id) } }
        }
    }

    @ViewBuilder private var count: some View {
        let text = Text("\(todo.doneItems)/\(todo.items.count)")
        Group {
            if isCurrent {
                text
            } else {
                Button(action: toggleOpen) {
                    HStack(spacing: 3) {
                        text
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .bold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isOpen ? "Hide sub-items" : "Show sub-items")
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    private var bar: some View {
        GeometryReader { track in
            Capsule().fill(.primary.opacity(0.13))
            Capsule().fill(.blue)
                .frame(width: track.size.width * CGFloat(todo.doneItems) / CGFloat(todo.items.count))
        }
        .frame(height: isCurrent ? 4 : 3)
        .padding(.leading, isCurrent ? 26 : 39)
        .padding(.trailing, 22)
        .accessibilityHidden(true)
    }
}

struct TodoProgress: View {
    let progress: (done: Int, total: Int)

    var body: some View {
        let share = Double(progress.done) / Double(progress.total)
        HStack(spacing: 9) {
            ZStack {
                Circle().stroke(.primary.opacity(0.13), lineWidth: 3)
                Circle().trim(from: 0, to: share)
                    .stroke(.blue, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 17, height: 17)
            .padding(1.5)
            .accessibilityHidden(true)
            Text(share, format: .percent.precision(.fractionLength(0))).fontWeight(.semibold)
            Text("\(progress.done) of \(progress.total) done").foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct TodoCheck: View {
    let todo: Todo
    @ObservedObject var model: AvatarModel

    var body: some View {
        Button {
            withAnimation(.spring(duration: 0.25)) { _ = model.todos.update(todo.id) { $0.done.toggle() } }
        } label: {
            Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(todo.done ? AnyShapeStyle(.blue) : AnyShapeStyle(.secondary))
                .contentShape(Circle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(todo.done ? "Untick \(todo.text)" : "Tick \(todo.text)")
    }
}

/// Return and a click elsewhere both save. Return leaves the field empty, so
/// the save that follows when it closes does nothing. A field that stays open
/// closes on Return once it is empty.
struct TodoField: View {
    let prompt: String
    @State var text = ""
    var staysOpen = false
    @ObservedObject var model: AvatarModel
    let commit: (String) -> Void
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain)
            .font(.callout)
            .focused($focused)
            .onAppear {
                model.onType?()
                focused = true
            }
            .onSubmit {
                let finished = text.isEmpty || !staysOpen
                commit(text)
                text = ""
                if finished { close() }
            }
            .onExitCommand {
                text = ""
                close()
            }
            .onChange(of: focused) { _, focused in
                guard !focused else { return }
                commit(text)
                close()
            }
    }
}

struct TodoBlank: View {
    let allDone: Bool

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: allDone ? "checkmark.circle" : "plus.circle.dashed")
                .font(.system(size: 30, weight: .light))
                .padding(.bottom, 4)
            Text(allDone ? "All done" : "Nothing to do").font(.title3.weight(.semibold)).foregroundStyle(.primary)
            if allDone {
                Text("Add the next task below.")
            } else {
                HStack(spacing: 4) {
                    Text("Add a task below, or press")
                    ForEach(["Hyper", "T"], id: \.self) {
                        Text($0)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}
