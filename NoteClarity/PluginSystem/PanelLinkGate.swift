import AppKit

/// Decides whether a link inside a plugin panel may open in the default browser.
///
/// WebKit reports a scripted `element.click()` exactly like a real click, and a
/// URL can carry document text, so every open needs the user's own answer.
final class PanelLinkGate {
    enum Choice { case open, cancel, block }

    private static let maxShownURLLength = 300
    /// The DNS limit. The prompt must show the whole host, so a longer one is refused.
    private static let maxHostLength = 253

    private let ask: (URL) -> Choice
    private let open: (URL) -> Void
    private var pending = false
    private var blocked = false

    init(ask: @escaping (URL) -> Choice, open: @escaping (URL) -> Void) {
        self.ask = ask
        self.open = open
    }

    convenience init(pluginName: String, pluginID: String) {
        self.init(ask: { Self.prompt(for: $0, pluginName: pluginName, pluginID: pluginID) },
                  open: { NSWorkspace.shared.open($0) })
    }

    /// Asks on the next main-queue turn, because the prompt is modal and WebKit is
    /// still waiting for its navigation decision. Requests made while one is waiting
    /// or on screen are dropped, so script cannot stack prompts. `isCurrent` is false
    /// once the requesting panel is gone; its request then neither asks nor opens.
    func request(_ url: URL, isCurrent: @escaping () -> Bool) {
        guard !blocked, !pending, let host = url.host, host.count <= Self.maxHostLength else { return }
        pending = true
        DispatchQueue.main.async { [self] in
            defer { pending = false }
            guard isCurrent() else { return }
            switch ask(url) {
            case .open: if isCurrent() { open(url) }
            case .cancel: break
            case .block: blocked = true
            }
        }
    }

    static func promptDetail(for url: URL, pluginName: String, pluginID: String) -> String {
        let full = url.absoluteString
        let shown = full.count > maxShownURLLength
            ? "\(full.prefix(maxShownURLLength))… (\(full.count) characters)"
            : full
        return "The plugin “\(pluginName)” (\(pluginID)) wants to open this address in your browser. "
            + "The address can contain text from your document.\n\nSite: \(url.host ?? "unknown")\n\n\(shown)"
    }

    static func makeAlert(for url: URL, pluginName: String, pluginID: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Open a link from a plugin?"
        alert.informativeText = promptDetail(for: url, pluginName: pluginName, pluginID: pluginID)
        // Cancel is the default: a prompt that appears mid-typing must not open on Return.
        // Set by hand because AppKit gives a button titled "Cancel" only the Escape key.
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: "Open Link")
        alert.addButton(withTitle: "Block Links From This Plugin")
        return alert
    }

    private static func prompt(for url: URL, pluginName: String, pluginID: String) -> Choice {
        choice(for: makeAlert(for: url, pluginName: pluginName, pluginID: pluginID).runModal())
    }

    static func choice(for response: NSApplication.ModalResponse) -> Choice {
        switch response {
        case .alertSecondButtonReturn: return .open
        case .alertThirdButtonReturn: return .block
        default: return .cancel
        }
    }
}
