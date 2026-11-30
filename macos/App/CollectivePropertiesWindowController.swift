import AppKit
import ExplorerAdapters
import ExplorerDomain

/// Get Info for several items at once: how many, where from, what they hold and their total size.
final class CollectivePropertiesWindowController: NSWindowController, NSWindowDelegate {
    var onClose: () -> Void = {}
    private let items: [FileItem]
    private var values: [String: NSTextField] = [:]
    private var token: CancellationToken?

    init(items: [FileItem]) {
        self.items = items
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 230), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "\(items.count) Items Info"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.setAccessibilityIdentifier("collective-properties-window")
        build()
        load()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        token?.cancel()
        onClose()
    }

    private func build() {
        let grid = NSGridView()
        for label in ["Selection", "Where", "Contains", "Total size"] {
            let value = NSTextField(wrappingLabelWithString: "…")
            value.isSelectable = true
            value.setAccessibilityLabel(label)
            let title = NSTextField(labelWithString: label + ":")
            title.alignment = .right
            title.textColor = .secondaryLabelColor
            grid.addRow(with: [title, value])
            values[label] = value
        }
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.columnSpacing = 10
        grid.translatesAutoresizingMaskIntoConstraints = false
        guard let content = window?.contentView else { return }
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 24), grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
        ])
    }

    private static func plural(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

    private func load() {
        values["Selection"]?.stringValue = Self.plural(items.count, "item")
        let parents = Set(items.compactMap { $0.location.parent?.uri })
        values["Where"]?.stringValue = parents.count == 1 ? (items[0].location.parent?.displayName ?? "—") : "Several locations"
        values["Contains"]?.stringValue = "Calculating…"
        values["Total size"]?.stringValue = "Calculating…"
        let token = CancellationToken()
        self.token = token
        let items = items
        DispatchQueue.global(qos: .userInitiated).async {
            guard let summary = SelectionSizer.summarize(items, token: token) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, !token.isCancelled else { return }
                self.values["Contains"]?.stringValue = Self.plural(summary.files, "file") + ", " + Self.plural(summary.folders, "folder")
                self.values["Total size"]?.stringValue = "\(ByteFormat.string(summary.bytes)) (\(summary.bytes) bytes)"
            }
        }
    }
}
