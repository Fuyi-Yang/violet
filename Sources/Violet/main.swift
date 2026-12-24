import AVFoundation
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let playback = Playback()
    var events: Events!
    private let prefs = UserDefaults.standard
    private(set) var status: NSStatusItem!
    private var loading = false
    private var errorText: String?
    private(set) var backgrounds: [Background] = []
    private(set) var current: Background?
    private var thumbnails: [String: NSImage] = [:]
    private var pending: [URL] = []
    private var ready = false
    private let editor = GroupEditor()
    let overlayEditor = OverlayEditor()
    private weak var header: PlaybackHeader?
    private(set) var library = GroupLibrary()
    private var preparation: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        status.menu = menu
        #if VALIDATE
        // A failed or interrupted previous test must not affect this run.
        if !CommandLine.arguments.contains("--restore"), let id = Bundle.main.bundleIdentifier, id.hasSuffix(".Validation") {
            prefs.removePersistentDomain(forName: id)
        }
        #endif
        playback.accent.style = BarStyle(rawValue: prefs.string(forKey: "barStyle") ?? "") ?? .glow
        playback.conditions.manual = prefs.bool(forKey: "paused")
        playback.conditions.pauseOnBattery = prefs.bool(forKey: "battery")
        playback.conditions.pauseOnLowPower = prefs.bool(forKey: "lowPower")
        events = Events(playback)
        playback.onError = { [weak self] message in
            self?.stopGroup()
            self?.playback.stop()
            self?.errorText = message
            self?.updateIcon()
        }
        backgrounds = Movie.catalog()
        library = GroupLibrary.read(from: prefs, available: Set(backgrounds.map(\.id)))
        let resumed = library.active?.entries.first { $0.id == library.entryID }
        let saved = resumed?.backgroundID ?? prefs.string(forKey: "backgroundID")
        let initial = backgrounds.first { $0.id == saved } ?? backgrounds[0]
        updateIcon()
        Task {
            do {
                let asset: AVURLAsset
                do { asset = try await activate(initial, group: library.active, index: library.index ?? 0) }
                catch {
                    guard initial.id != backgrounds[0].id else { throw error }
                    asset = try await activate(backgrounds[0])
                    errorText = "Saved background unavailable"
                }
                #if VALIDATE
                runValidation(self, asset)
                #else
                _ = asset
                #endif
            } catch {
                errorText = error.localizedDescription
                #if VALIDATE
                print("Unable to load video", error)
                exit(1)
                #endif
            }
            ready = true
            updateIcon()
            openPending()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        pending += urls.filter { $0.pathExtension.lowercased() == "violettheme" }
        openPending()
    }

    private func openPending() {
        guard ready, !loading, !pending.isEmpty else { return }
        enqueueImport(pending.removeFirst(), art: .silk)
    }

    func applicationWillTerminate(_ notification: Notification) {
        preparation?.cancel()
        events.stop()
        playback.stop()
    }

    private func updateIcon() {
        let button = status.button
        if errorText != nil || playback.conditions.manual {
            button?.image = NSImage(systemSymbolName: errorText == nil ? "pause.circle" : "exclamationmark.triangle",
                                    accessibilityDescription: "Violet")
        } else {
            button?.image = StatusMark.image()
        }
        let mode = library.active.map { "Group · " + $0.name } ?? "Single Background"
        button?.toolTip = "Violet · " + (errorText ?? mode + " · " + (current?.info.name ?? "Loading…"))
        updateHeader()
    }

    private func updateHeader() {
        guard let header else { return }
        let state = loading || !ready ? "Loading…" : playback.looper == nil ? "Idle" : playback.pauseReason ?? "Playing"
        header.update(group: library.active, index: library.index,
                      background: current?.info.name ?? (ready ? "No background" : "Loading…"), state: state)
    }

    private func backgroundsMenu() -> NSMenu {
        let menu = NSMenu(title: "Backgrounds")
        menu.autoenablesItems = false
        for (index, background) in backgrounds.enumerated() {
            if index == Background.bundled.count { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: background.info.name, action: #selector(selectBackground(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = background.id
            item.state = current?.id == background.id ? .on : .off
            item.isEnabled = ready && !loading
            item.toolTip = OverlaySettings.read(for: background.id, original: background.info).art.title + " · " + background.info.name
            if thumbnails[background.id] == nil {
                thumbnails[background.id] = StatusMark.thumbnail(background.preview)
            }
            item.image = thumbnails[background.id]
        }
        menu.addItem(.separator())
        let add = menu.addItem(withTitle: "Add Background…", action: #selector(choose), keyEquivalent: "")
        add.target = self
        add.isEnabled = ready && !loading
        if let current, current.imported {
            let remove = menu.addItem(withTitle: "Remove Current Background…", action: #selector(removeCurrent), keyEquivalent: "")
            remove.target = self
            remove.isEnabled = !loading
        }
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ text: String, _ action: Selector? = nil, checked: Bool = false, enabled: Bool = true) {
            let item = menu.addItem(withTitle: text, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled && action != nil
            item.state = checked ? .on : .off
        }
        let state = playback.conditions
        let summary = NSMenuItem()
        summary.view = PlaybackHeader()
        menu.addItem(summary)
        header = summary.view as? PlaybackHeader
        updateHeader()
        if let errorText { add(String(errorText.prefix(60))) }
        menu.addItem(.separator())
        add(state.manual ? "Play" : "Pause", #selector(toggle), enabled: playback.looper != nil)
        if library.activeID != nil { add("Stop Group", #selector(stopGroup), enabled: ready && !loading) }
        menu.addItem(.separator())
        let choices = menu.addItem(withTitle: "Backgrounds", action: nil, keyEquivalent: "")
        choices.submenu = backgroundsMenu()
        let groups = menu.addItem(withTitle: "Groups", action: nil, keyEquivalent: "")
        groups.submenu = groupsMenu()
        choices.state = library.activeID == nil && current != nil ? .on : .off
        groups.state = library.activeID != nil ? .on : .off
        menu.addItem(.separator())
        add("Customize Overlay…", #selector(customizeOverlay), enabled: current != nil && !loading)
        let styles = NSMenu()
        styles.autoenablesItems = false
        for style in BarStyle.allCases {
            let item = styles.addItem(withTitle: style.title, action: #selector(selectStyle(_:)), keyEquivalent: "")
            item.representedObject = style.rawValue
            item.target = self
            item.state = playback.accent.style == style ? .on : .off
        }
        let appearance = menu.addItem(withTitle: "Menu Bar Style", action: nil, keyEquivalent: "")
        appearance.submenu = styles
        add("Pause on Battery", #selector(battery), checked: state.pauseOnBattery)
        add("Pause in Low Power Mode", #selector(lowPower), checked: state.pauseOnLowPower)
        let login = SMAppService.mainApp.status
        add(login == .requiresApproval ? "Cancel Login Request" : "Launch at Login",
            #selector(toggleLogin), checked: login == .enabled)
        if login == .requiresApproval {
            add("Approve in Login Items…", #selector(openLogin))
        }
        menu.addItem(.separator())
        add("Quit Violet", #selector(quit))
    }

    @objc func toggle() {
        playback.conditions.manual.toggle()
        prefs.set(playback.conditions.manual, forKey: "paused")
        updateIcon()
    }

    @objc private func customizeOverlay() {
        guard let current else { return }
        overlayEditor.show(current, palette: playback.accent.palette) { [weak self] settings in
            self?.applyOverlay(settings, to: current)
        }
    }

    func applyOverlay(_ settings: OverlaySettings, to background: Background) {
        guard backgrounds.contains(where: { $0.id == background.id }) else { return }
        settings.save(for: background.id, original: background.info)
        playback.updateOverlay(settings, for: background.id)
    }

    @objc private func selectStyle(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let style = BarStyle(rawValue: value) else { return }
        playback.setStyle(style)
        prefs.set(value, forKey: "barStyle")
        updateIcon()
    }

    @objc private func battery() {
        playback.conditions.pauseOnBattery.toggle()
        prefs.set(playback.conditions.pauseOnBattery, forKey: "battery")
    }

    @objc private func lowPower() {
        playback.conditions.pauseOnLowPower.toggle()
        prefs.set(playback.conditions.pauseOnLowPower, forKey: "lowPower")
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval { openLogin() }
            }
        } catch { show(error) }
    }

    @objc private func openLogin() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func choose() {
        let panel = NSOpenPanel()
        let package = UTType(exportedAs: "com.fuyi-yang.violet.theme", conformingTo: .package)
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .init(filenameExtension: "m4v")!, package]
        panel.treatsFilePackagesAsDirectories = false
        panel.message = "Add a local video or a Violet theme. Themes include their own menu bar design."
        panel.prompt = "Add Background"
        let choices = NSPopUpButton(frame: .zero, pullsDown: false)
        choices.addItems(withTitles: BarArt.allCases.map(\.title))
        choices.selectItem(withTitle: BarArt.silk.title)
        let accessory = NSStackView(views: [NSTextField(labelWithString: "For plain videos"), choices])
        accessory.orientation = .horizontal
        accessory.frame.size = accessory.fittingSize
        panel.accessoryView = accessory
        panel.isAccessoryViewDisclosed = true
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            enqueueImport(url, art: BarArt.allCases[choices.indexOfSelectedItem])
        }
    }

    @objc private func selectBackground(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let background = backgrounds.first(where: { $0.id == id }),
              ready, !loading else { return }
        if current?.id == id && errorText == nil {
            stopGroup()
            return
        }
        performChange { try await self.activate(background) }
    }

    @objc private func removeCurrent() {
        guard let old = current, old.imported else { return }
        let alert = NSAlert()
        alert.messageText = "Remove “" + old.info.name + "” from Violet?"
        alert.informativeText = "Violet will switch to \(backgrounds[0].info.name) and delete its private copy. Your original file will stay where it is."
        if library.groups.contains(where: { $0.entries.contains { $0.backgroundID == old.id } }) {
            alert.informativeText += " Violet will remove it from all groups and delete any groups left empty."
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        performChange { try await self.removeImport(old) }
    }

    func removeImport(_ old: Background) async throws {
        guard old.imported, backgrounds.contains(where: { $0.id == old.id }) else { return }
        try await activate(backgrounds[0])
        try FileManager.default.removeItem(at: Movie.library.appendingPathComponent(old.id))
        overlayEditor.close(for: old.id)
        OverlaySettings.remove(for: old.id)
        backgrounds.removeAll { $0.id == old.id }
        thumbnails[old.id] = nil
        library.reconcile(available: Set(backgrounds.map(\.id)))
        library.write(to: prefs)
    }

    private func performChange(_ action: @escaping @MainActor () async throws -> Void) {
        guard ready, !loading else { return }
        loading = true
        Task {
            defer { loading = false; updateIcon(); openPending() }
            do { try await action() }
            catch { show(error) }
        }
    }

    private func enqueueImport(_ url: URL, art: BarArt) {
        performChange { try await self.importBackground(url, art: art) }
    }

    func importBackground(_ url: URL, art: BarArt) async throws {
        let new = try await Movie.imported(url, art: art, existing: backgrounds)
        backgrounds.append(new)
        try await activate(new)
    }

    @discardableResult
    private func activate(_ background: Background, group: AnimationGroup? = nil,
                          index: Int = 0) async throws -> AVURLAsset {
        let asset = try await Movie.validate(background.url)
        preparation?.cancel()
        playback.load(asset, theme: background.info, backgroundID: background.id)
        record(background, group: group, index: index)
        return asset
    }

    private func show(_ error: Error) {
        NSApp.activate()
        NSAlert(error: error).runModal()
    }
}

extension App {
    private func groupsMenu() -> NSMenu {
        let menu = NSMenu(title: "Groups")
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ action: Selector, to parent: NSMenu, group: AnimationGroup? = nil) -> NSMenuItem {
            let item = parent.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = ready && !loading
            item.representedObject = group?.id
            return item
        }
        add("New Group…", #selector(newGroup), to: menu)
        guard !library.groups.isEmpty else { return menu }
        menu.addItem(.separator())
        let edit = NSMenu(title: "Edit Group")
        let delete = NSMenu(title: "Delete Group")
        for group in library.groups {
            let item = add(group.name, #selector(playGroup(_:)), to: menu, group: group)
            item.state = library.activeID == group.id ? .on : .off
            item.toolTip = "Play in order · \(group.entries.count) " + (group.entries.count == 1 ? "background" : "backgrounds")
            add(group.name, #selector(editGroup(_:)), to: edit, group: group)
            add(group.name, #selector(deleteGroup(_:)), to: delete, group: group)
        }
        menu.addItem(.separator())
        for submenu in [edit, delete] {
            menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu
        }
        return menu
    }

    private func selectedGroup(_ item: NSMenuItem) -> AnimationGroup? {
        library.groups.first { $0.id == item.representedObject as? UUID }
    }

    @objc private func newGroup() {
        var name = "New Group"
        var number = 2
        while library.groups.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            name = "New Group \(number)"
            number += 1
        }
        let entry = GroupEntry(backgroundID: current?.id ?? backgrounds[0].id)
        showEditor(AnimationGroup(name: name, entries: [entry]), isNew: true)
    }

    @objc private func editGroup(_ item: NSMenuItem) {
        if let group = selectedGroup(item) { showEditor(group, isNew: false) }
    }

    private func showEditor(_ group: AnimationGroup, isNew: Bool) {
        let names = library.groups.filter { $0.id != group.id }.map(\.name)
        editor.show(group: group, isNew: isNew, backgrounds: backgrounds, otherNames: names) { [weak self] draft, play in
            guard let self else { return false }
            let available = Set(self.backgrounds.map(\.id))
            if self.loading {
                let alert = NSAlert()
                alert.messageText = "A background is loading. Try saving again in a moment."
                alert.runModal()
                return false
            }
            if let row = draft.entries.firstIndex(where: { !available.contains($0.backgroundID) }) {
                let alert = NSAlert()
                alert.messageText = "Background \(row + 1) was removed from Violet."
                alert.informativeText = "Choose another background for this row or remove it from the group."
                alert.runModal()
                return false
            }
            self.saveGroup(draft, play: play)
            return true
        }
    }

    func saveGroup(_ group: AnimationGroup, play: Bool) {
        guard !group.entries.isEmpty else { return }
        let editingActive = library.activeID == group.id
        library.save(group)
        library.write(to: prefs)
        if play || editingActive {
            let index = play ? 0 : library.index ?? 0
            if editingActive { stopGroup() }
            start(group, at: index)
        }
    }

    @objc private func playGroup(_ item: NSMenuItem) {
        if let group = selectedGroup(item) { start(group, at: 0) }
    }

    private func start(_ group: AnimationGroup, at index: Int) {
        guard let background = backgrounds.first(where: { $0.id == group.entries[index].backgroundID }) else { return }
        if current?.id == background.id, playback.looper != nil {
            preparation?.cancel()
            playback.cancelRotation()
            record(background, group: group, index: index)
        } else {
            performChange { try await self.activate(background, group: group, index: index) }
        }
    }

    @objc private func deleteGroup(_ item: NSMenuItem) {
        guard let group = selectedGroup(item) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(group.name)”?"
        alert.informativeText = "All backgrounds will stay in your library."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete Group").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        if library.activeID == group.id { stopGroup() }
        library.remove(group.id)
        library.write(to: prefs)
    }

    @objc private func stopGroup() {
        preparation?.cancel()
        preparation = nil
        playback.cancelRotation()
        library.stop()
        library.write(to: prefs)
        updateIcon()
    }

    private func record(_ background: Background, group: AnimationGroup?, index: Int) {
        current = background
        errorText = nil
        prefs.set(background.id, forKey: "backgroundID")
        if let group {
            library.select(group, at: index)
            if group.entries.count > 1 {
                playback.schedule(after: Double(group.entries[index].seconds)) { [weak self] in
                    self?.advance(group, to: group.next(after: index), from: index)
                }
            }
        } else {
            library.stop()
        }
        library.write(to: prefs)
        updateIcon()
    }

    private func advance(_ group: AnimationGroup, to index: Int, from origin: Int) {
        guard index != origin else {
            stopGroup()
            errorText = "No other background in this group could play"
            updateIcon()
            return
        }
        let entry = group.entries[index]
        let skip = { [weak self] in
            self?.advance(group, to: group.next(after: index), from: origin)
        }
        preparation = Task {
            guard !Task.isCancelled else { return }
            guard let background = backgrounds.first(where: { $0.id == entry.backgroundID }) else {
                skip()
                return
            }
            if background.id == current?.id {
                record(background, group: group, index: index)
                return
            }
            do {
                let asset = try await Movie.validate(background.url)
                let sample = background.info.palette == nil ? await BarPalette.sample(asset) : nil
                guard !Task.isCancelled else { return }
                playback.blend(to: asset, theme: background.info, sampled: sample, backgroundID: background.id) { [weak self] success in
                    if success { self?.record(background, group: group, index: index) }
                    else { skip() }
                }
            } catch {
                if !Task.isCancelled { skip() }
            }
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = App()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
