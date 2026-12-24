import AppKit
import SwiftUI

@MainActor
final class GroupEditor: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(group: AnimationGroup, isNew: Bool, backgrounds: [Background], otherNames: [String],
              onSave: @escaping (AnimationGroup, Bool) -> Bool) {
        NSApp.activate()
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }

        let editor = GroupForm(group: group, backgrounds: backgrounds, otherNames: otherNames,
                               cancel: { [weak self] in self?.window?.close() }) { [weak self] draft, play in
            if onSave(draft, play) { self?.window?.close() }
        }
        let panel = EditorWindow(contentViewController: NSHostingController(rootView: editor))
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.tabbingMode = .disallowed
        panel.title = isNew ? "New Group" : "Edit Group"
        let visibleRows = min(7, max(3, group.entries.count))
        panel.setContentSize(NSSize(width: 616, height: 186 + 53 * visibleRows))
        panel.center()
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

// The menu bar app has no Edit menu to dispatch the standard shortcuts.
private final class EditorWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command && key == "w" { performClose(nil); return true }
        guard let field = firstResponder as? NSText else { return super.performKeyEquivalent(with: event) }
        switch (flags, key) {
        case (.command, "a"): field.selectAll(nil)
        case (.command, "x"): field.cut(nil)
        case (.command, "c"): field.copy(nil)
        case (.command, "v"): field.paste(nil)
        case (.command, "z"): field.undoManager?.undo()
        case ([.command, .shift], "z"): field.undoManager?.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

private struct GroupForm: View {
    // Keep unfinished edits (including an empty text field) out of the saved model.
    struct Row: Identifiable {
        let id: UUID
        var backgroundID: String
        var duration: String

        init(_ entry: GroupEntry) {
            id = entry.id
            backgroundID = entry.backgroundID
            duration = String(entry.seconds)
        }

        var entry: GroupEntry? {
            guard let seconds = Int32(duration.trimmingCharacters(in: .whitespaces)), seconds > 0 else { return nil }
            return GroupEntry(id: id, backgroundID: backgroundID, seconds: Int(seconds))
        }
    }

    let group: AnimationGroup
    let backgrounds: [Background]
    let otherNames: [String]
    let cancel: () -> Void
    let onSave: (AnimationGroup, Bool) -> Void
    let previews: [String: NSImage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var name: String
    @State private var rows: [Row]

    init(group: AnimationGroup, backgrounds: [Background], otherNames: [String],
         cancel: @escaping () -> Void, onSave: @escaping (AnimationGroup, Bool) -> Void) {
        self.group = group
        self.backgrounds = backgrounds
        self.otherNames = otherNames
        self.cancel = cancel
        self.onSave = onSave
        previews = Dictionary(uniqueKeysWithValues: backgrounds.compactMap { background in
            StatusMark.thumbnail(background.preview).map { (background.id, $0) }
        })
        _name = State(initialValue: group.name)
        _rows = State(initialValue: group.entries.map(Row.init))
    }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var error: String? {
        if title.isEmpty { return "Enter a group name." }
        if title.count > 80 { return "Use 80 characters or fewer for the group name." }
        if title.rangeOfCharacter(from: .controlCharacters) != nil { return "Use a single line for the name." }
        if otherNames.contains(where: { $0.localizedCaseInsensitiveCompare(title) == .orderedSame }) {
            return "A group with this name already exists."
        }
        if rows.isEmpty { return "Add at least one background." }
        if let index = rows.firstIndex(where: { $0.entry == nil }) {
            if let value = Double(rows[index].duration), value > Double(Int32.max) {
                return "The maximum duration is 2,147,483,647 seconds."
            }
            return "Enter at least 1 second for background \(index + 1). Use whole seconds."
        }
        return nil
    }

    private func save(play: Bool) {
        guard error == nil else { return }
        onSave(AnimationGroup(id: group.id, name: title, entries: rows.compactMap(\.entry)), play)
    }

    var body: some View {
        let issue = error
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Group name")
                TextField("Group name", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            ScrollViewReader { scroll in
                HStack {
                    Text("Play order").font(.headline)
                    Spacer()
                    Menu {
                        ForEach(backgrounds, id: \.id) { background in
                            Button(background.info.name) {
                                rows.append(Row(GroupEntry(backgroundID: background.id)))
                            }
                        }
                    } label: {
                        Label("Add Background", systemImage: "plus")
                    }
                    .fixedSize()
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach($rows) { $row in
                            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                                entryRow($row, index: index).id(row.id)
                                if index < rows.count - 1 { Divider().padding(.leading, 42) }
                            }
                        }
                    }
                }
                .background(.background, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                .onChange(of: rows.count) { old, new in
                    if new > old, let id = rows.last?.id { scroll.scrollTo(id, anchor: .bottom) }
                }
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                Label(rows.count == 1 ? "One background loops continuously. Add another to crossfade."
                      : reduceMotion ? "Backgrounds loop in order with a brief crossfade."
                      : "Backgrounds loop in order with a 2-second crossfade.", systemImage: "repeat")
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") { save(play: false) }
                    .keyboardShortcut("s")
                    .disabled(issue != nil)
                Button("Save and Play") { save(play: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(issue != nil)
            }
        }
        .padding(20)
        .frame(minWidth: 570, minHeight: 320)
    }

    private func entryRow(_ row: Binding<Row>, index: Int) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 20)
            if let image = previews[row.wrappedValue.backgroundID] {
                Image(nsImage: image).accessibilityHidden(true)
            } else {
                Image(systemName: "photo")
                    .frame(width: 56, height: 32)
                    .foregroundStyle(.secondary)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
            }
            Picker("Background \(index + 1)", selection: row.backgroundID) {
                ForEach(backgrounds, id: \.id) { background in
                    Text(background.info.name).tag(background.id)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
            HStack(spacing: 4) {
                TextField("Seconds", text: row.duration)
                    .accessibilityLabel("Seconds for background \(index + 1)")
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 94)
                Text("sec").foregroundStyle(.secondary)
            }
            Group {
                Button("Move up", systemImage: "chevron.up") { rows.swapAt(index, index - 1) }
                    .disabled(index == 0)
                    .help("Move up")
                Button("Move down", systemImage: "chevron.down") { rows.swapAt(index, index + 1) }
                    .disabled(index == rows.count - 1)
                    .help("Move down")
                Button("Remove from group", systemImage: "minus.circle") { rows.remove(at: index) }
                    .disabled(rows.count == 1)
                    .help("Remove from group")
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
