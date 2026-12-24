import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class OverlayEditor: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private var editingID: String?

    func show(_ background: Background, palette: BarPalette?, onEdit: @escaping (OverlaySettings) -> Void) {
        NSApp.activate()
        if let window, editingID == background.id {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        window?.close()
        // Pin edits to this entry even if playback advances while the panel is open.
        let form = OverlayForm(background: background, palette: palette, onEdit: onEdit,
                               done: { [weak self] in self?.window?.close() })
        let panel = NSWindow(contentViewController: NSHostingController(rootView: form))
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.styleMask = [.titled, .closable, .miniaturizable]
        panel.tabbingMode = .disallowed
        panel.title = "Customize Overlay"
        panel.center()
        editingID = background.id
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func close(for id: String) {
        if editingID == id { window?.close() }
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        editingID = nil
    }
}

private struct OverlayForm: View {
    let background: Background
    let original: OverlaySettings
    let thumbnail: NSImage?
    let onEdit: (OverlaySettings) -> Void
    let done: () -> Void
    @State private var value: OverlaySettings
    @State private var base: BarPalette?

    init(background: Background, palette: BarPalette?, onEdit: @escaping (OverlaySettings) -> Void,
         done: @escaping () -> Void) {
        self.background = background
        self.onEdit = onEdit
        self.done = done
        original = OverlaySettings(background.info)
        thumbnail = background.preview.flatMap(NSImage.init(contentsOf:))
        let saved = OverlaySettings.read(for: background.id, original: background.info)
        _value = State(initialValue: saved)
        _base = State(initialValue: original.palette ?? (saved.colors.isEmpty ? palette : nil))
    }

    private var swatches: [CGColor] {
        let palette = value.palette ?? base ?? .fallback
        return [palette.left, palette.center, palette.right]
    }

    private func hex(_ color: NSColor) -> String {
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded()))
        }.joined()
    }

    private func color(_ i: Int) -> Binding<Color> {
        Binding(get: { Color(cgColor: swatches[i]) }, set: { color in
            var codes = swatches.map { hex(NSColor(cgColor: $0) ?? .black) }
            codes[i] = hex(NSColor(color))
            value.colors = codes
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                        .frame(width: 96, height: 58).clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(background.info.name).font(.title3.weight(.semibold)).lineLimit(1)
                        .truncationMode(.middle)
                    Text("Changes save to this wallpaper.").foregroundStyle(.secondary)
                }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 16) {
                GridRow {
                    Text("Design")
                    Picker("Design", selection: $value.art) {
                        ForEach(BarArt.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().gridCellColumns(2)
                }
                GridRow {
                    Text("Colors")
                    HStack(spacing: 12) {
                        ForEach(0..<3) { i in
                            ColorPicker(["Left", "Center", "Right"][i], selection: color(i), supportsOpacity: false)
                                .controlSize(.small)
                        }
                    }.gridCellColumns(2)
                }
                GridRow {
                    Text("Opacity")
                    Slider(value: $value.opacity, in: 0...1, step: 0.01)
                        .accessibilityLabel("Overlay opacity")
                    Text(value.opacity, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().frame(width: 50, alignment: .trailing)
                }
                GridRow {
                    Text("Speed")
                    Slider(value: $value.speed, in: 0.25...2, step: 0.05)
                        .accessibilityLabel("Overlay speed")
                        .accessibilityValue(String(format: "%.2f times", value.speed))
                    Text(String(format: "%.2f×", value.speed))
                        .monospacedDigit().frame(width: 50, alignment: .trailing)
                }
            }
            Text("For motion, choose Theme · Animated in Menu Bar Style. Pause, Reduce Motion and Low Power Mode keep the artwork still.")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Button("Reset to Original") { value = original }.disabled(value == original)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 428).fixedSize(horizontal: false, vertical: true)
        .onChange(of: value) { _, next in onEdit(next) }
        .task {
            if base == nil, let asset = try? await Movie.validate(background.url) {
                base = await BarPalette.sample(asset)
            }
        }
    }
}
