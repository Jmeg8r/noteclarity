import AppKit

/// TextKit 2 code editor view. Adds overwrite (OVR) mode, current-line
/// highlighting, spaces-for-tab insertion, and CRLF-normalizing paste.
///
/// No initializers are declared so the class inherits
/// `init(usingTextLayoutManager:)` and always builds a TextKit 2 stack.
final class CodeTextView: NSTextView {

    var overwriteMode = false {
        didSet { if oldValue != overwriteMode { onOverwriteModeChange?() } }
    }
    var onOverwriteModeChange: (() -> Void)?

    var highlightCurrentLine = true
    var insertSpacesForTab = true
    var tabWidth = 4

    var autocompleteEnabled = false
    var autoPopupEnabled = false
    private let autoPopupDebouncer = Debouncer(0.35)

    // MARK: Completion

    /// The gate lives here, not in the key handler: `complete(_:)` is also
    /// AppKit's own binding for bare Escape, so gating only ⌥Esc would let
    /// the popup through with the feature off.
    override func complete(_ sender: Any?) {
        guard autocompleteEnabled else { return }
        super.complete(sender)
    }

    // MARK: Overwrite mode

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let string = Self.withoutCarriageReturns(string)
        var repl = replacementRange
        if overwriteMode,
           repl.location == NSNotFound,
           let s = string as? String, !s.isEmpty, !s.contains("\n"),
           selectedRange().length == 0 {
            let loc = selectedRange().location
            let ns = self.string as NSString
            if loc < ns.length {
                let next = ns.rangeOfComposedCharacterSequence(at: loc)
                let c = ns.character(at: loc)
                // Never overwrite the line break; typing at end-of-line inserts.
                if c != 10 && c != 13 {
                    repl = NSRange(location: loc, length: next.length)
                }
            }
        }
        super.insertText(string, replacementRange: repl)

        // Auto-popup rides the typing chokepoint (paste never triggers it).
        if autocompleteEnabled, autoPopupEnabled,
           let s = string as? String, s.count == 1,
           let scalar = s.unicodeScalars.first,
           CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
            autoPopupDebouncer.call { [weak self] in self?.complete(nil) }
        }
    }

    override func keyDown(with event: NSEvent) {
        // 114 is the Insert/Help key; classic Notepad++ overwrite toggle.
        if event.keyCode == 114 {
            overwriteMode.toggle()
            return
        }
        // 53 is Escape; ⌥Esc triggers word completion. Every other Escape
        // combination falls through to AppKit (incl. popup dismissal).
        if event.keyCode == 53,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option {
            complete(nil)
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Tabs

    override func insertTab(_ sender: Any?) {
        guard insertSpacesForTab, tabWidth > 0 else {
            super.insertTab(sender)
            return
        }
        let sel = selectedRange()
        let ns = string as NSString
        let lineStart = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0)).location
        let column = sel.location - lineStart
        let count = tabWidth - (column % tabWidth)
        insertText(String(repeating: " ", count: count), replacementRange: sel)
    }

    // MARK: Paste

    override func paste(_ sender: Any?) {
        // Keep the buffer LF-only even when the clipboard carries CRLF/CR text.
        if let s = NSPasteboard.general.string(forType: .string), Self.holdsCarriageReturn(s) {
            // No second try another way: that could insert the text unconverted, or twice.
            if !readSelection(from: .general, type: .string) { NSSound.beep() }
            return
        }
        super.paste(sender)
    }

    // MARK: Text AppKit inserts itself

    // The text is converted before AppKit starts, never by refusing its change and making
    // another: AppKit goes on with the ranges it had, which deletes text beside a second
    // selection and commits an input method's text twice.

    /// Compared by UTF-16 unit: `contains("\r")` is false for a CRLF, which is one Character.
    static func holdsCarriageReturn(_ text: String) -> Bool { text.utf16.contains(0x0D) }

    /// `string` as AppKit passes it, a `String` or an `NSAttributedString`, with every CRLF
    /// and lone CR as one LF. Attributes are kept.
    static func withoutCarriageReturns(_ string: Any) -> Any {
        if let text = string as? String {
            return holdsCarriageReturn(text) ? LineEnding.normalizeToLF(text) : text
        }
        guard let attributed = string as? NSAttributedString, holdsCarriageReturn(attributed.string) else { return string }
        let copy = NSMutableAttributedString(attributedString: attributed)
        for ending in ["\r\n", "\r"] {
            copy.mutableString.replaceOccurrences(of: ending, with: "\n", options: .literal,
                                                  range: NSRange(location: 0, length: copy.length))
        }
        return copy
    }

    /// An input method's text in progress. Its selection is relative to that text, so it
    /// moves with the conversion.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let plain = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        guard Self.holdsCarriageReturn(plain), selectedRange.location != NSNotFound,
              selectedRange.location <= Int.max - selectedRange.length else {
            super.setMarkedText(Self.withoutCarriageReturns(string), selectedRange: selectedRange,
                                replacementRange: replacementRange)
            return
        }
        let start = LineEnding.offsetAfterNormalizing(selectedRange.location, in: plain)
        let end = LineEnding.offsetAfterNormalizing(selectedRange.location + selectedRange.length, in: plain)
        super.setMarkedText(Self.withoutCarriageReturns(string),
                            selectedRange: NSRange(location: start, length: end - start),
                            replacementRange: replacementRange)
    }

    /// The two names AppKit uses for plain text. Its untyped read picks the older one.
    private static let plainTextTypes: Set<NSPasteboard.PasteboardType> =
        [.string, NSPasteboard.PasteboardType("NSStringPboardType")]

    /// Plain text from a pasteboard (paste, and AppKit's reads for a drop or a service) is
    /// read here. AppKit is given a pasteboard that already holds the converted text.
    /// Other pasteboard types are passed on as they are.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard Self.plainTextTypes.contains(type),
              let text = pboard.string(forType: type) ?? pboard.string(forType: .string),
              Self.holdsCarriageReturn(text) else {
            return super.readSelection(from: pboard, type: type)
        }
        let converted = NSPasteboard(name: NSPasteboard.Name("nc-converted-\(UUID().uuidString)"))
        defer { converted.releaseGlobally() }
        converted.clearContents()
        guard converted.setString(LineEnding.normalizeToLF(text), forType: .string) else { return false }
        return super.readSelection(from: converted, type: .string)
    }

    // MARK: Current line highlight

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightCurrentLine,
              selectedRange().length == 0,
              let lm = textLayoutManager
        else { return }

        let caret = selectedRange().location
        guard let caretLocation = lm.location(lm.documentRange.location, offsetBy: caret) else { return }

        var fragment: NSTextLayoutFragment?
        lm.enumerateTextLayoutFragments(from: caretLocation, options: [.ensuresLayout]) { frag in
            fragment = frag
            return false
        }
        guard let frag = fragment else { return }

        var lineRect = frag.layoutFragmentFrame
        // Narrow the highlight to the caret's visual line within a wrapped paragraph.
        let fragStart = lm.offset(from: lm.documentRange.location, to: frag.rangeInElement.location)
        let local = caret - fragStart
        let lineFragments = frag.textLineFragments
        for (i, lf) in lineFragments.enumerated() {
            let r = lf.characterRange
            let isLast = i == lineFragments.count - 1
            if local >= r.location && (local < r.location + r.length || (isLast && local <= r.location + r.length)) {
                lineRect = lf.typographicBounds.offsetBy(dx: frag.layoutFragmentFrame.minX,
                                                         dy: frag.layoutFragmentFrame.minY)
                break
            }
        }

        let draw = NSRect(x: 0,
                          y: lineRect.minY + textContainerInset.height,
                          width: bounds.width,
                          height: lineRect.height)
        guard draw.intersects(rect) else { return }
        EditorTheme.currentLine.setFill()
        draw.fill()
    }
}
