import AppKit

/// A status readout, separate from the menu's selectable commands.
@MainActor
final class PlaybackHeader: NSView {
    private let symbol = NSImageView()
    private let heading = NSTextField(labelWithString: "")
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        symbol.contentTintColor = .labelColor
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        name.font = .menuFont(ofSize: 13)
        detail.font = .systemFont(ofSize: 12)
        detail.alphaValue = 0.84
        addSubview(symbol)
        for field in [heading, name, detail] {
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            addSubview(field)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func update(group: AnimationGroup?, index: Int?, background: String, state: String) {
        let grouped = group != nil
        let mode = grouped ? "Group" : "Single Background"
        heading.stringValue = mode + " · " + state
        symbol.image = NSImage(systemSymbolName: grouped ? "photo.stack" : "photo",
                               accessibilityDescription: nil)
        name.stringValue = group?.name ?? background
        if let group, let index {
            detail.stringValue = "\(index + 1) of \(group.entries.count) · \(background)"
        } else {
            detail.stringValue = ""
        }
        detail.isHidden = detail.stringValue.isEmpty
        frame.size = NSSize(width: max(256, ceil(heading.intrinsicContentSize.width) + 48),
                            height: detail.isHidden ? 48 : 66)
        let summary = [heading, name, detail].map(\.stringValue).filter { !$0.isEmpty }.joined(separator: ", ")
        setAccessibilityLabel(summary)
        toolTip = summary
        needsLayout = true
    }

    override func layout() {
        super.layout()
        symbol.frame = NSRect(x: 10, y: bounds.height - 24, width: 18, height: 18)
        for (offset, field) in [heading, name, detail].enumerated() {
            field.frame = NSRect(x: 31, y: bounds.height - 24 - CGFloat(offset * 18),
                                 width: bounds.width - 43, height: 18)
        }
    }
}
