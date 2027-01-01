import SwiftUI
import AppKit
import Combine

// MARK: - Document

enum DocumentFileState: Equatable { case onDisk, missing }

final class Document: ObservableObject, Identifiable {
    /// Stable across relaunches (persisted in session.json) so draft-backup
    /// filenames survive the restore boundary.
    let id: UUID
    /// The name the user opened, possibly a link. For display and plugins only.
    @Published var url: URL?
    /// The file the buffer belongs to. Watching, reloading and saving all use
    /// this, so a link redirected while the document is open changes nothing.
    private(set) var file: URL?
    /// `file` as last read, saved or knowingly kept over; anything else on disk
    /// is an outside change the user has not seen. nil when unknown.
    private(set) var disk: DiskVersion?
    @Published var isDirty = false
    @Published var fileState: DocumentFileState = .onDisk
    @Published var encoding: FileEncoding
    @Published var lineEnding: LineEnding
    /// The file on disk uses more than one line ending; saving applies `lineEnding` to all of it.
    @Published var hasMixedLineEndings = false
    @Published var language: Language
    var languageIsManual = false
    var fileWatcher: FileWatcher?
    var isHandlingExternalChange = false

    /// Per-document undo history, kept across tab switches.
    let undoManager = UndoManager()

    /// Bookmarks + changed-line markers; mutated synchronously by the
    /// controller's didProcessEditing and read by the ruler.
    var lineMarkers = LineMarkers()

    /// Text held before the editor controller exists (open / session restore).
    var pendingText: String
    var pendingCursor = 0
    var controller: EditorController?

    private static var untitledCounter = 0
    private let untitledName: String

    var displayName: String { url?.lastPathComponent ?? untitledName }

    var currentText: String { controller?.text ?? pendingText }

    /// The path plugins are given: the opened name while it still leads to the
    /// document's file, otherwise that file.
    var reportedPath: String? {
        guard let file else { return url?.path }
        guard let url, let current = try? FileSaver.target(of: url), FileSaver.isSameFile(file, current) else {
            return file.path
        }
        return url.path
    }

    init(url: URL?, text: String, encoding: FileEncoding, lineEnding: LineEnding, language: Language,
         id: UUID = UUID()) {
        self.id = id
        self.url = url
        self.pendingText = text
        self.encoding = encoding
        self.lineEnding = lineEnding
        self.language = language
        if url == nil {
            Document.untitledCounter += 1
            untitledName = Document.untitledCounter == 1 ? "Untitled" : "Untitled \(Document.untitledCounter)"
        } else {
            untitledName = "Untitled"
        }
    }

    func bind(to file: URL?, disk: DiskVersion?) {
        self.file = file
        self.disk = disk
    }
}

// MARK: - Toasts

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

enum SidebarTab: Hashable {
    case functions, files
    case plugin(String)
}

// MARK: - AppState

/// Application hub: owns documents, the active tab, the plugin manager, session
/// persistence, and all cross-cutting editor operations.
final class AppState: ObservableObject {
    static let shared = AppState()

    let settings = AppSettings.shared
    let plugins = PluginManager()
    let findState = FindState()

    @Published var documents: [Document] = []
    @Published var activeID: Document.ID?
    @Published var status = EditorStatus()
    @Published var overwriteMode = false
    @Published var sidebarVisible = true
    @Published var rightPanelVisible = false
    @Published var bottomPanelVisible = false
    @Published var selectedSidebarTab: SidebarTab = .functions
    @Published var selectedRightPanelID: String?
    @Published var selectedBottomPanelID: String?
    @Published var findBarVisible = false
    @Published var findFocusToken = UUID()
    @Published var findFocusReplace = false
    @Published var symbols: [Symbol] = []
    @Published var toasts: [Toast] = []
    @Published var recentFiles: [String] = []

    private var lastWordCount = 0
    private let highlightDebouncer = Debouncer(0.15)
    private let symbolsDebouncer = Debouncer(0.45)
    private let wordsDebouncer = Debouncer(0.3)
    private let changedEventDebouncer = Debouncer(0.25)
    private let selectionEventDebouncer = Debouncer(0.12)
    private let sessionDebouncer = Debouncer(2.0)
    private let activeRecheckDebouncer = Debouncer(0.25)
    private var settingsSink: AnyCancellable?

    var activeDocument: Document? { documents.first { $0.id == activeID } }

    var activeController: EditorController? {
        activeDocument.map { controller(for: $0) }
    }

    private static let recentsKey = "nc.recentFiles"

    private init() {
        recentFiles = AppProfile.defaults.stringArray(forKey: Self.recentsKey) ?? []
        settings.apply()
        plugins.host = self
        settingsSink = settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.applySettingsToEditors() }
        }
        if !AppProfile.isTesting { plugins.loadAll() }
        restoreSession()
        if documents.isEmpty { newDocument() }
        // Backstop for the kqueue watchers: files changed while the app was
        // in the background are caught the moment it becomes active again.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.activeRecheckDebouncer.call { self?.recheckAllDocumentsForExternalChanges() }
        }
    }

    // MARK: Support directories

    static var supportDirectory: URL { AppProfile.supportDirectory }

    private static var draftsDirectory: URL = {
        let dir = supportDirectory.appendingPathComponent("Drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static var sessionURL: URL {
        supportDirectory.appendingPathComponent("session.json")
    }

    /// True only if the folder can be reached and nothing in it has this name.
    /// `fileExists` also says no when it was not allowed to look, and a folder that
    /// is a link to a disk that is not connected seems to hold nothing. The name is
    /// looked up in the folder as opened, so both answers are about the same folder.
    private static func isAbsent(_ url: URL) -> Bool {
        let folder = Darwin.open(url.deletingLastPathComponent().path, O_SEARCH)
        guard folder >= 0 else { return false }
        defer { Darwin.close(folder) }
        var info = stat()
        return fstatat(folder, url.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT
    }

    // MARK: Editor controllers

    func controller(for document: Document) -> EditorController {
        if let c = document.controller { return c }
        let c = EditorController(document: document, initialText: document.pendingText)
        document.controller = c
        document.pendingText = ""
        c.applySettings(settings)
        c.textView.overwriteMode = overwriteMode
        c.onEdit = { [weak self, weak document] in
            guard let self, let document else { return }
            self.documentEdited(document)
        }
        c.onTextReplaced = { [weak self, weak document] range, delta, isExact in
            guard let self, let document, document.id == self.activeID,
                  let scope = self.findState.scopeRange else { return }
            self.findState.scopeRange = SearchEngine.adjustScope(scope, editedRange: range, delta: delta, isExact: isExact)
        }
        c.onSelectionChange = { [weak self, weak document] in
            guard let self, let document, document.id == self.activeID else { return }
            self.selectionChanged()
        }
        c.textView.onOverwriteModeChange = { [weak self, weak c] in
            guard let self, let c else { return }
            self.setOverwriteMode(c.textView.overwriteMode)
        }
        c.onBookmarksChanged = { [weak self] in self?.scheduleSessionSave() }
        c.highlightNow()
        // Setting the initial string leaves the caret at the end; restore the
        // session position (0 for freshly opened files).
        c.jump(to: document.pendingCursor)
        return c
    }

    // MARK: Document lifecycle

    @discardableResult
    func newDocument() -> Document {
        let d = Document(url: nil, text: "",
                         encoding: settings.defaultEncoding,
                         lineEnding: settings.defaultLineEnding,
                         language: .plaintext)
        documents.append(d)
        activate(d)
        return d
    }

    func openViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        open(urls: panel.urls)
    }

    func open(urls: [URL]) {
        for url in urls { openOne(url) }
    }

    /// Files beyond this size are refused outright — everything past open is
    /// synchronous full-buffer TextKit work that would beachball the app.
    static let openSizeLimit = TextFileReader.sizeLimit

    /// Serial so multi-file opens finish in request order.
    private let openQueue = DispatchQueue(label: "nc.file-open", qos: .userInitiated)

    /// Every name of one file (path, symlink, hard link) shares one tab.
    private func openDocument(for url: URL, otherThan excluded: Document? = nil) -> Document? {
        let file = (try? FileSaver.target(of: url)) ?? url
        // By device and inode too: a document's file may have been moved since it was read.
        // The document that read this very file comes before one whose path now leads to it.
        let others = documents.filter { $0.id != excluded?.id }
        if let identity = ((try? FileStamp.of(file)) ?? nil)?.identity,
           let owner = others.first(where: { $0.disk?.stamp.identity == identity }) { return owner }
        // Then the tab that sits at this very path, before one whose own path is a link to it.
        if let holder = others.first(where: { $0.file == file }) { return holder }
        return others.first { $0.file.map { FileSaver.isSameFile($0, file) } ?? false }
    }

    /// Shows the tab that already holds a file the user opened. If that file was
    /// moved since, the tab follows it, so saving does not recreate the old name.
    /// A tab that cannot follow, or whose file landed on a name another tab holds,
    /// is not shown: a message says why.
    private func activate(_ document: Document, openedAs url: URL) {
        guard let file = try? FileSaver.target(of: url), let own = document.file, own != file else {
            return activate(document)
        }
        // The file was moved onto a name another open tab holds. Neither tab is the
        // file the user opened: one saves to the old name, the other read a file
        // that is gone. Asked before the hard-link shortcut, which a link put back
        // at the old name would take.
        if let holder = documents.first(where: { $0.id != document.id && $0.file == file }) {
            showToast("“\(url.lastPathComponent)” now holds the moved file of the open document “\(document.displayName)”, and is also open in the tab “\(holder.displayName)”. Close one of the two tabs, then open the file again.")
            return
        }
        guard !isStillNamed(own, file) else { return activate(document) }
        // The review activates the document to ask about it.
        let shown = activeDocument
        handleExternalChange(document, .modified, at: file)
        if document.file == file {
            document.url = url
            return activate(document)
        }
        // Only if the review is what took the screen, and nothing was shown since.
        if let shown, shown.id != document.id, activeID == document.id,
           documents.contains(where: { $0.id == shown.id }) { activate(shown) }
        // It could not follow, so it still saves to its old name and is not what
        // the user opened.
        showToast("“\(url.lastPathComponent)” is the moved file of the open document “\(document.displayName)”, which could not follow it. Close that tab and open the file again.")
    }

    /// True when `name` is itself an entry of `file` (the same path or a hard link).
    /// A symbolic link put at the old name, or at a folder on the way to it, leads
    /// there too, but goes away with the link.
    private func isStillNamed(_ name: URL, _ file: URL) -> Bool {
        guard (try? FileSaver.target(of: name)) == name else { return false }
        guard let entry = ((try? FileStamp.of(name)) ?? nil)?.identity,
              let target = ((try? FileStamp.of(file)) ?? nil)?.identity else { return false }
        return entry == target
    }

    /// Another tab that is bound to this very path, or that read the file now there.
    /// Narrower than `openDocument`: a tab whose own path is a link to it does not count.
    private func claimant(of file: URL, otherThan document: Document) -> Document? {
        let identity = ((try? FileStamp.of(file)) ?? nil)?.identity
        return documents.first {
            $0.id != document.id
                && ($0.file == file || (identity != nil && $0.disk?.stamp.identity == identity))
        }
    }

    private func openOne(_ url: URL) {
        let std = url.standardizedFileURL
        if let existing = openDocument(for: std) {
            activate(existing, openedAs: std)
            return
        }
        // Size gate before reading a byte (P2-02).
        if let bytes = (try? FileManager.default.attributesOfItem(atPath: std.path))?[.size] as? Int,
           bytes > Self.openSizeLimit {
            showToast("\(std.lastPathComponent) is \(bytes / 1_000_000) MB — beyond the \(Self.openSizeLimit / 1_000_000) MB editor limit.")
            return
        }
        // Read + decode off-main (P2-02); document creation stays on main.
        openQueue.async { [weak self] in
            let result: Result<(FileEncoding.DecodedFile, TextFileReader.Snapshot), Error>
            do {
                let snapshot = try TextFileReader.snapshot(std)
                result = .success((FileEncoding.decode(snapshot.data), snapshot))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .failure(let error):
                    self.showToast("Could not open \(std.lastPathComponent): \(error.localizedDescription)")
                case .success(let (decoded, snapshot)):
                    self.finishOpen(std, decoded, snapshot)
                }
            }
        }
    }

    private func finishOpen(_ std: URL, _ decoded: FileEncoding.DecodedFile, _ snapshot: TextFileReader.Snapshot) {
        // A second open of the same file may have raced the background read.
        if let existing = openDocument(for: snapshot.file) {
            activate(existing, openedAs: std)
            return
        }
        if decoded.looksBinary {
            guard confirmBinaryOpen(std) else { return }
        }
        if decoded.hadDecodingErrors {
            showToast("\(std.lastPathComponent) contained bytes invalid in its declared encoding — recovered as \(decoded.encoding.displayName).")
        }
        let eol = LineEnding.detect(in: decoded.text, default: settings.defaultLineEnding)
        let text = LineEnding.normalizeToLF(decoded.text)
        let firstLine = text.prefix(300).components(separatedBy: "\n").first ?? ""
        let language = Language.detect(url: std, firstLine: firstLine)
        let d = Document(url: std, text: text, encoding: decoded.encoding, lineEnding: eol, language: language)
        d.bind(to: snapshot.file, disk: snapshot.disk)
        d.hasMixedLineEndings = LineEnding.isMixed(in: decoded.text)

        // Notepad++ behavior: an untouched lone Untitled tab is replaced by the opened file.
        let replaceable = documents.count == 1 ? documents.first : nil
        documents.append(d)
        if let r = replaceable, r.url == nil, !r.isDirty, r.currentText.isEmpty {
            documents.removeAll { $0.id == r.id }
        }
        startWatching(d)
        activate(d)
        addRecent(std)
    }

    private func confirmBinaryOpen(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "“\(url.lastPathComponent)” looks like a binary file."
        alert.informativeText = "Editing and saving it as text can corrupt it. Open anyway?"
        alert.addButton(withTitle: "Open Anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func activate(_ document: Document) {
        let isSwitching = activeID != document.id
        activeID = document.id
        _ = controller(for: document)
        if isSwitching {
            findState.scopeRange = nil
            findState.options.inSelection = false
        }
        refreshStatus()
        refreshSymbols()
        // "Opened" doubles as buffer-activated so panels track the visible document.
        emitDocumentEvent(.documentOpened, document)
        scheduleSessionSave()
    }

    enum SaveChoice { case save, dontSave, cancel }

    /// Modal questions, replaceable so tests never open one.
    lazy var askSaveBeforeClosing: (Document) -> SaveChoice = { [unowned self] in promptSave(for: $0) }
    lazy var askReload: (Document, _ textChanged: Bool) -> Bool = { [unowned self] in reloadAlert(for: $0, textChanged: $1) }

    func promptSave(for document: Document) -> SaveChoice {
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes made to “\(document.displayName)”?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .dontSave
        default: return .cancel
        }
    }

    func requestClose(_ document: Document) {
        requestClose(document, knownMissing: documentsKnownMissing())
    }

    private func requestClose(_ document: Document, knownMissing: Set<UUID>) {
        if document.isDirty {
            activate(document)
            switch askSaveBeforeClosing(document) {
            case .save:
                guard saveBeforeClosing(document, knownMissing: knownMissing) else { return }
            case .dontSave:
                document.isDirty = false
            case .cancel:
                return
            }
        }
        forceClose(document)
    }

    /// False if the document must stay open: it was not saved, or it is unsaved again. A
    /// plugin can edit it in the saved event, which is sent before the save returns, and a
    /// look at the file can fail just after the save.
    private func saveBeforeClosing(_ document: Document, knownMissing: Set<UUID>) -> Bool {
        guard save(document, recreatesMissing: knownMissing.contains(document.id)) else { return false }
        guard document.isDirty else { return true }
        showToast(document.fileState == .missing
            ? "“\(document.displayName)” was saved, but its file cannot be found now, so it stays open."
            : "“\(document.displayName)” was saved, but counts as unsaved again, so it stays open.")
        return false
    }

    func closeActive() {
        if let d = activeDocument { requestClose(d) }
    }

    func closeOthers(keeping document: Document) {
        let knownMissing = documentsKnownMissing()
        for d in documents where d.id != document.id {
            requestClose(d, knownMissing: knownMissing)
        }
    }

    /// The tabs already marked as having no file. Taken before the first question of a
    /// close or quit: a mark set while a question is open is behind it, unseen.
    private func documentsKnownMissing() -> Set<UUID> {
        Set(documents.filter { $0.fileState == .missing }.map(\.id))
    }

    private func forceClose(_ document: Document) {
        guard let idx = documents.firstIndex(where: { $0.id == document.id }) else { return }
        document.fileWatcher = nil   // deterministic fd cleanup on rapid open/close
        documents.remove(at: idx)
        if activeID == document.id {
            let next = idx < documents.count ? documents[idx] : documents.last
            if let next { activate(next) }
        }
        if documents.isEmpty { newDocument() }
        scheduleSessionSave()
    }

    // MARK: Saving

    @discardableResult
    func save(_ document: Document) -> Bool { save(document, recreatesMissing: true) }

    /// `recreatesMissing` is false after a close or quit question about a file the user was
    /// not told is gone. It was probably moved or renamed, so its old name is not written
    /// again: the tab stays open, marked, and the next save does recreate it.
    private func save(_ document: Document, recreatesMissing: Bool) -> Bool {
        guard let url = document.url else { return saveAs(document) }
        // Where the file is, and whether it is there, are fixed now: a question
        // about an outside change can stay open for as long as the user likes.
        let destination: Destination
        do {
            let file = try document.file ?? FileSaver.target(of: url)
            let wasThere = try FileStamp.of(file) != nil
            guard wasThere || recreatesMissing else {
                if document.fileState != .missing { handleExternalChange(document, .missing) }
                showToast("“\(document.displayName)” is no longer at \(file.path), so nothing was saved. Save again to recreate it there, or use Save As.")
                return false
            }
            let folder = try FileSaver.folder(of: file)
            guard settleOutsideChange(document) else { return false }
            if let adopted = document.file, adopted != file {
                // The user was just asked about that other file by name and kept this text for it.
                destination = try Destination(adopted, replacing: document.disk)
            } else {
                guard try (FileStamp.of(file) != nil) == wasThere else {
                    throw FileSaver.SaveError.changed(file.lastPathComponent)
                }
                destination = Destination(file, in: folder, replacing: wasThere ? document.disk : nil)
            }
        } catch {
            showToast("Save failed: \(error.localizedDescription)")
            return false
        }
        guard write(document, to: destination, as: url) else { return false }
        if let opened = document.file, let current = try? FileSaver.target(of: url),
           !FileSaver.isSameFile(opened, current) {
            showToast("“\(document.displayName)” now points to a different file. Saved to the one you opened: \(opened.path)")
        }
        return true
    }

    @discardableResult
    func saveAs(_ document: Document) -> Bool {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = document.url?.lastPathComponent ?? "\(document.displayName).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return saveAs(document, to: url)
    }

    /// The part after the panel, so tests can drive it.
    func saveAs(_ document: Document, to url: URL) -> Bool {
        // Captured now, before any question: this is what the panel confirmed.
        var destination: Destination
        do {
            let file = try FileSaver.target(of: url)
            destination = try Destination(file, replacing: FileSaver.version(of: file))
        } catch {
            showToast("Save failed: \(error.localizedDescription)")
            return false
        }
        if openDocument(for: destination.file, otherThan: document) != nil {
            showToast("“\(url.lastPathComponent)” is open in another tab. Close that tab first, or choose another name.")
            return false
        }
        // The panel's "Replace?" says nothing about changes made in this very file.
        // A draft restored while its folder was away has no file yet; its name still says which it is.
        // Nor is its own file always at its own name: it may have been moved, which its
        // device and inode still show.
        let own = document.file ?? document.url.flatMap({ try? FileSaver.target(of: $0) })
        let isOwn = own.map { FileSaver.isSameFile($0, destination.file) } ?? false
            || destination.expected?.identity == document.disk?.stamp.identity
        // Reviewing the file where it is now binds the document to it. That only
        // stands if the save goes through, or the user chose to reload from there:
        // this review always asks, also for a clean document with automatic reload on.
        // The review also sets whether the file mixes line endings; that goes back too.
        let binding = (file: document.file, disk: document.disk, mixed: document.hasMixedLineEndings)
        var wasReviewed = false
        if destination.expected != nil, isOwn {
            wasReviewed = true
            guard settleOutsideChange(document, at: destination.file) else { return false }
            destination = Destination(destination.file, in: destination.folder, replacing: document.disk)
        }
        guard write(document, to: destination, as: url) else {
            if wasReviewed {
                let hasMoved = document.file != binding.file
                document.bind(to: binding.file, disk: binding.disk)
                document.hasMixedLineEndings = binding.mixed
                if hasMoved { startWatching(document) }
            }
            return false
        }
        startWatching(document)   // re-point (or first-arm) the watcher at the new path
        if !document.languageIsManual {
            let detected = Language.detect(url: url, firstLine: "")
            if detected != .plaintext, detected != document.language {
                setLanguage(detected, for: document, manual: false)
            }
        }
        addRecent(url)
        return true
    }

    func saveActive() { if let d = activeDocument { save(d) } }
    func saveActiveAs() { if let d = activeDocument { saveAs(d) } }

    enum UnencodableSaveChoice { case convertToUTF8, saveLossy, cancel }

    /// Asks what a save does with characters the encoding cannot hold.
    /// Replaceable so tests never open a modal.
    lazy var askUnencodableSave: (Document) -> UnencodableSaveChoice = { [unowned self] in promptUnencodableSave(for: $0) }

    private func promptUnencodableSave(for document: Document) -> UnencodableSaveChoice {
        let alert = NSAlert()
        alert.messageText = "“\(document.displayName)” contains characters that \(document.encoding.displayName) cannot represent."
        alert.informativeText = "Convert the document to UTF-8 (keeps every character), or save anyway replacing the unrepresentable ones."
        alert.addButton(withTitle: "Convert to UTF-8")
        alert.addButton(withTitle: "Save Lossy")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .convertToUTF8
        case .alertSecondButtonReturn: return .saveLossy
        default: return .cancel
        }
    }

    /// Asks before a save rewrites a mixed-ending file in one style.
    /// Replaceable so tests never open a modal.
    var confirmMixedEndingsSave: (Document) -> Bool = { document in
        AppState.mixedEndingsAlert(for: document).runModal() == .alertFirstButtonReturn
    }

    static func mixedEndingsAlert(for document: Document) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "“\(document.displayName)” uses more than one kind of line ending."
        alert.informativeText = "Saving will change every line to \(document.lineEnding.menuName), including lines you did not edit. To use a different style, cancel and choose one in the status bar."
        alert.addButton(withTitle: "Convert and Save")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// False when the save should stop: the user took the disk version, or it
    /// could not be read. Errors finding the file are left for the write to report.
    /// `place` is where the document's file is now, when that is not where it was read.
    private func settleOutsideChange(_ document: Document, at place: URL? = nil) -> Bool {
        // Unbound when its folder was missing at restore; it may be back by now.
        guard let file = place ?? document.file ?? document.url.flatMap({ try? FileSaver.target(of: $0) }),
              (try? FileStamp.of(file)) ?? nil != nil else { return true }
        // Read, not just stamped: sync tools can restore a changed file's old date.
        // Read in pieces, so a file saved past the open limit can be saved again.
        // Unchanged since this document read it, unless another tab claims it too:
        // then the review below refuses.
        if let disk = document.disk, (try? FileSaver.version(of: file)) == disk,
           claimant(of: file, otherThan: document) == nil { return true }
        switch handleExternalChange(document, .modified, at: place, asksBeforeReload: place != nil) {
        case .same, .kept: return true
        case .reloaded, .unresolved: return false
        }
    }

    /// Where a save goes and what may be replaced there, fixed before the user is
    /// asked anything so that nothing appearing meanwhile is overwritten.
    private struct Destination {
        let file: URL
        /// nil when nothing was there.
        let expected: FileStamp?
        /// The contents seen there. Compared again at the write, because a
        /// changed file can be given its old date back.
        let digest: String?
        /// The folder the file is in, so one swapped in meanwhile gets nothing.
        let folder: FileIdentity

        init(_ file: URL, replacing version: DiskVersion?) throws {
            self.init(file, in: try FileSaver.folder(of: file), replacing: version)
        }

        init(_ file: URL, in folder: FileIdentity, replacing version: DiskVersion?) {
            self.file = file
            self.folder = folder
            expected = version?.stamp
            digest = version?.digest
        }
    }

    private func write(_ document: Document, to destination: Destination, as url: URL) -> Bool {
        if document.hasMixedLineEndings {
            guard confirmMixedEndingsSave(document) else { return false }
        }
        // Text can reach the buffer with a CRLF or a lone CR in it (a replacement, typed
        // input, AppKit's own entry points). The whole text is converted once, here, so the
        // file holds only the document's line ending, unless `textForSave` finds that the
        // converted file would not read back as the same text. It is asked again for each
        // encoder this save turns to, since the answer depends on the bytes.
        let buffer = document.currentText
        let ending = document.lineEnding
        var serialized = ending.textForSave(buffer) { document.encoding.encodeExact($0) }
        var encoded = document.encoding.encodeExact(serialized)
        // Without a mark nothing in the file says it is UTF-16, so the next read
        // has to recognise it. When it would not, the mark goes back on.
        var gainsMark: FileEncoding?
        let chosen = document.encoding
        if let bytes = encoded, !chosen.isRecognised(in: bytes) {
            let marked = chosen.marked
            gainsMark = marked
            serialized = ending.textForSave(buffer) { marked.encodeExact($0) }
            encoded = marked.encodeExact(serialized)
        }
        if encoded == nil {
            // Exact encoding impossible (e.g. emoji into Latin-1). Never
            // substitute silently (P1-04) — conversion, loss, or cancel is the
            // user's explicit call.
            let choice = askUnencodableSave(document)
            // The question is modal, and work that was already queued still runs while it is
            // open. The answer was given for the text taken above: writing that text and
            // marking the tab saved would lose whatever the tab holds now (P2-36).
            if choice != .cancel, !document.currentText.utf8.elementsEqual(buffer.utf8) {
                showToast("“\(document.displayName)” changed while the question was open. Nothing was saved.")
                return false
            }
            switch choice {
            case .convertToUTF8:
                document.encoding = .utf8
                serialized = ending.textForSave(buffer) { FileEncoding.utf8.encodeExact($0) }
                encoded = FileEncoding.utf8.encodeExact(serialized)
                showToast("Converted to UTF-8.")
            case .saveLossy:
                let lossy = document.encoding
                serialized = ending.textForSave(buffer) { lossy.encodeLossy($0) }
                encoded = lossy.encodeLossy(serialized)
                showToast("Saved with unrepresentable characters replaced.")
            case .cancel:
                return false
            }
        }
        guard let payload = encoded else {
            showToast("Save failed: text could not be encoded as \(document.encoding.displayName).")
            return false
        }
        // Bracket the write: it usually replaces the inode, so the watcher must
        // re-arm afterwards anyway, and tearing it down first guarantees our
        // own save is never reported as an external change.
        document.fileWatcher?.pauseForOwnWrite()
        let stamp: FileStamp
        do {
            stamp = try FileSaver.write(payload, to: destination.file, expecting: destination.expected,
                                        digest: destination.digest, folder: destination.folder)
        } catch {
            switch error {
            // The write had begun, so the file may hold neither version.
            case FileSaver.SaveError.damaged, FileSaver.SaveError.lost:
                // This buffer may be the only good copy: protect it with a draft.
                document.isDirty = true
                scheduleSessionSave()
            default: break
            }
            document.fileWatcher?.resumeAfterOwnWrite()
            showToast("Save failed: \(error.localizedDescription)")
            return false
        }
        // Before the saved event, which reports the document's path.
        if document.url != url { document.url = url }
        document.isDirty = false
        document.hasMixedLineEndings = false
        document.fileState = .onDisk
        document.lineMarkers.markSaved()
        document.bind(to: destination.file, disk: DiskVersion(stamp: stamp, data: payload))
        document.fileWatcher?.resumeAfterOwnWrite()
        if let gainsMark {
            document.encoding = gainsMark
            showToast("Saved as \(gainsMark.displayName): without a byte-order mark this text would not be read back as \(chosen.displayName).")
        }
        if document.id == activeID { refreshStatus() }   // repaint orange bars green
        emitDocumentEvent(.documentSaved, document)
        scheduleSessionSave()
        return true
    }

    // MARK: External file changes

    private func startWatching(_ document: Document) {
        guard let url = document.url else { return }
        let file = document.file ?? url
        let watcher = FileWatcher(url: file)
        watcher.onChange = { [weak self, weak document] kind in
            guard let self, let document else { return }
            self.handleExternalChange(document, kind)
        }
        document.fileWatcher = watcher
        // A restored document's file may have vanished while the app was
        // closed — surface that now instead of waiting for an event.
        if !FileManager.default.fileExists(atPath: file.path) {
            document.fileState = .missing
            document.isDirty = true
        }
    }

    private enum ExternalChangeOutcome {
        /// The disk matches the buffer.
        case same
        case reloaded
        /// The user saw the change and kept the buffer.
        case kept
        case unresolved
    }

    @discardableResult
    private func handleExternalChange(_ document: Document, _ kind: FileWatcher.ChangeKind,
                                      isReloadCommand: Bool = false, at place: URL? = nil,
                                      asksBeforeReload: Bool = false) -> ExternalChangeOutcome {
        guard !document.isHandlingExternalChange else { return .unresolved }   // kqueue vs didBecomeActive double-fire
        document.isHandlingExternalChange = true
        defer { document.isHandlingExternalChange = false }
        guard let url = place ?? document.file ?? document.url else { return .unresolved }

        switch kind {
        case .missing:
            document.fileState = .missing
            // No on-disk copy to be clean relative to; dirty also makes the
            // draft-backup system preserve the buffer.
            document.isDirty = true
            showToast("\(document.displayName) was deleted or moved.")
            scheduleSessionSave()
            return .unresolved
        case .modified:
            let snapshot: TextFileReader.Snapshot
            do { snapshot = try TextFileReader.snapshot(url) }
            catch {
                document.isDirty = true
                showToast("Could not reload \(document.displayName): \(error.localizedDescription). Current buffer retained.")
                scheduleSessionSave()
                return .unresolved
            }
            // The document's path may have become a link to some other file, which
            // the same text would not make the user's.
            // Another program saving a new file over this one also changes the identity,
            // and is no other file. One that arrives with other names already is.
            let isOtherFile = document.file != nil
                && document.disk?.stamp.identity != snapshot.disk.stamp.identity
                && (document.file != snapshot.file || (document.disk != nil && snapshot.disk.stamp.links > 1))
            // Asked whatever the path and the bytes say: a hard link put at this
            // document's own path leads to the other tab's file just the same.
            let refusesForAnotherTab = { [self] () -> Bool in
                guard openDocument(for: snapshot.file, otherThan: document) != nil else { return false }
                document.isDirty = true
                showToast("“\(document.displayName)” now leads to a file open in another tab. Use Save As to keep this text.")
                scheduleSessionSave()
                return true
            }
            if refusesForAnotherTab() { return .unresolved }
            // Touched, relinked or re-permissioned, but the same bytes: unsaved edits
            // are no less valid, so there is nothing to ask.
            if !isReloadCommand, !isOtherFile, snapshot.disk.digest == document.disk?.digest {
                document.fileState = .onDisk
                adopt(snapshot, for: document)
                return .same
            }
            let decoded = FileEncoding.decode(snapshot.data)
            let diskEOL = LineEnding.detect(in: decoded.text, default: document.lineEnding)
            let diskMixed = LineEnding.isMixed(in: decoded.text)
            let diskText = LineEnding.normalizeToLF(decoded.text)
            // Content AND metadata both count as changes (P1-05): an external
            // UTF-8/LF → UTF-16/CRLF conversion with identical visible text
            // must not be silently reversed by the next save.
            // By bytes: String equality ignores how accents are composed.
            let textChanged = !diskText.utf8.elementsEqual(document.currentText.utf8)
            let metadataChanged = decoded.encoding != document.encoding
                || diskEOL != document.lineEnding
                || diskMixed != document.hasMixedLineEndings
            guard textChanged || metadataChanged || isOtherFile else {
                // The disk caught up with the buffer — no nag.
                document.fileState = .onDisk
                adopt(snapshot, for: document)
                return .same
            }
            // Never without asking when it is another file: reloading shows it and
            // keeping makes the next save write to it.
            let reloadsUnasked = !isOtherFile && !document.isDirty && settings.autoReloadCleanDocuments && !asksBeforeReload
            // Taken before the question. When the texts are the same here, these are the
            // marks of the file's text too, and they are put back if the text is.
            let marksOfSameText = textChanged ? nil : document.lineMarkers
            let reload = reloadsUnasked
                || promptReload(for: document, textChanged: textChanged, leadsTo: isOtherFile ? snapshot.file : nil)
            // Another tab may have taken the file while the question was open. Asked
            // again before the text or the binding changes.
            if !reloadsUnasked, refusesForAnotherTab() { return .unresolved }
            if reload {
                // Compared again: asking makes the tab active, which sends "document.opened",
                // and the question is modal. A plugin can change the text at either moment,
                // and this branch marks the tab as saved (P2-37).
                let differsNow = !diskText.utf8.elementsEqual(document.currentText.utf8)
                if textChanged {
                    let controller = controller(for: document)
                    let caret = controller.textView.selectedRange().location
                    controller.setTextProgrammatic(diskText)
                    controller.jump(to: min(caret, controller.utf16Length), length: 0)
                } else if differsNow, let marksOfSameText {
                    // The texts were the same before the question, so this is an edit made
                    // since. It is taken back as an edit of its own, so that whatever follows
                    // an edit follows this one too: "document.changed", completion, undo.
                    let controller = controller(for: document)
                    let caret = controller.textView.selectedRange().location
                    controller.replaceAllUndoable(diskText)
                    if !diskText.utf8.elementsEqual(document.currentText.utf8) {
                        // The editor refused the edit. Other text must not stay in a tab
                        // that is marked as saved below.
                        controller.setTextProgrammatic(diskText)
                    }
                    // The text is again the one these marks were made on.
                    document.lineMarkers = marksOfSameText
                    controller.jump(to: min(caret, controller.utf16Length), length: 0)
                }
                // Reloading means matching the on-disk file completely: text,
                // encoding and line endings move together.
                if document.id == activeID, findState.scopeRange != nil {
                    // The selection was made in the replaced version.
                    findState.scopeRange = NSRange(location: 0, length: 0)
                }
                document.encoding = decoded.encoding
                document.lineEnding = diskEOL
                document.hasMixedLineEndings = diskMixed
                document.isDirty = false
                document.fileState = .onDisk
                if decoded.hadDecodingErrors {
                    showToast("\(document.displayName) contained bytes invalid in its declared encoding — recovered as \(decoded.encoding.displayName).")
                }
                if document.id == activeID { refreshStatus(); refreshSymbols() }
            } else {
                // "Keep Mine": buffer text AND buffer metadata are retained;
                // the next save rewrites the file in the buffer's format, after
                // asking if the file on disk now mixes line endings.
                document.hasMixedLineEndings = diskMixed
                document.fileState = .onDisk
                document.isDirty = true
            }
            // The version that was compared, not of the file now: a change made
            // while the question was open must be noticed too.
            adopt(snapshot, for: document)
            scheduleSessionSave()
            return reload ? .reloaded : .kept
        }
    }

    private func adopt(_ snapshot: TextFileReader.Snapshot, for document: Document) {
        let hasMoved = document.file != snapshot.file
        document.bind(to: snapshot.file, disk: snapshot.disk)
        if hasMoved { startWatching(document) }
    }

    /// The other file a reload question is about, while that question is open.
    private var reloadLeadsTo: URL?

    private func promptReload(for document: Document, textChanged: Bool, leadsTo other: URL?) -> Bool {
        activate(document)
        reloadLeadsTo = other
        defer { reloadLeadsTo = nil }
        return askReload(document, textChanged)
    }

    private func reloadAlert(for document: Document, textChanged: Bool) -> Bool {
        Self.reloadAlert(for: document, textChanged: textChanged, leadsTo: reloadLeadsTo)
            .runModal() == .alertFirstButtonReturn
    }

    static func reloadAlert(for document: Document, textChanged: Bool, leadsTo other: URL?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = document.disk == nil
            ? "“\(document.displayName)” may have changed since this draft was made."
            : textChanged
            ? "“\(document.displayName)” changed on disk."
            : "“\(document.displayName)” changed encoding or line endings on disk."
        alert.informativeText = document.isDirty
            ? "You have unsaved changes. Reloading will discard them."
            : "Reload to match the file on disk, or keep the current buffer."
        if let other {
            alert.messageText = "“\(document.displayName)” now leads to a different file."
            alert.informativeText = "It now leads to \(other.path). Reload to show that file"
                + (document.isDirty ? ", discarding your unsaved changes," : "")
                + " or keep the current text. If you keep it, saving writes to that file."
        }
        alert.addButton(withTitle: "Reload")
        alert.addButton(withTitle: "Keep Mine")
        return alert
    }

    func reloadActiveFromDisk() {
        guard let d = activeDocument, d.url != nil else { return }
        handleExternalChange(d, .modified, isReloadCommand: true)
    }

    // MARK: Bookmarks

    func toggleBookmarkOnCurrentLine() {
        guard let c = activeController else { return }
        c.toggleBookmark(atLine: c.status().line - 1)
    }

    func jumpToBookmark(backwards: Bool = false) {
        guard let c = activeController else { return }
        let marks = c.document.lineMarkers.bookmarks.sorted()
        guard !marks.isEmpty else { showToast("No bookmarks"); return }
        let currentLine = c.status().line - 1
        // Cyclic, mirroring findNext's wrap behavior.
        let target = backwards
            ? (marks.last { $0 < currentLine } ?? marks.last!)
            : (marks.first { $0 > currentLine } ?? marks.first!)
        guard target < c.lineStarts.count else { return }
        c.jump(to: c.lineStarts[target])
    }

    func recheckAllDocumentsForExternalChanges() {
        for d in documents {
            guard let file = d.file ?? d.url else { continue }
            guard FileManager.default.fileExists(atPath: file.path) else {
                if d.fileState != .missing { handleExternalChange(d, .missing) }
                continue
            }
            if d.fileState == .missing || (try? FileStamp.of(file)) != d.disk?.stamp {
                handleExternalChange(d, .modified)
            }
        }
    }

    // MARK: Edit plumbing

    private func documentEdited(_ document: Document) {
        scheduleSessionSave()
        guard document.id == activeID else { return }
        refreshStatus()
        highlightDebouncer.call { [weak self] in
            self?.activeController?.highlightNow()
        }
        symbolsDebouncer.call { [weak self] in
            self?.refreshSymbols()
        }
        changedEventDebouncer.call { [weak self] in
            guard let self, let d = self.activeDocument else { return }
            self.emitDocumentEvent(.documentChanged, d)
        }
        document.controller?.scheduleWordCacheRebuild()   // self-gates on the setting
    }

    private func selectionChanged() {
        refreshStatus()
        selectionEventDebouncer.call { [weak self] in
            guard let self, let c = self.activeController else { return }
            let sel = c.textView.selectedRange()
            self.plugins.emit(.selectionChanged, [
                "start": sel.location,
                "end": NSMaxRange(sel),
                "length": sel.length,
            ])
        }
    }

    func refreshStatus() {
        guard let c = activeController else { return }
        var s = c.status()
        s.words = lastWordCount
        status = s
        c.ruler.refresh(lineStarts: c.lineStarts, currentLine: s.line - 1,
                        markers: c.document.lineMarkers)
        wordsDebouncer.call { [weak self] in self?.recountWords() }
    }

    /// Shared "what is a word" definition — the status-bar counter and the
    /// autocomplete harvester must never drift apart.
    static let wordRegex = try? NSRegularExpression(pattern: #"[\p{L}\p{N}_'-]+"#)

    private func recountWords() {
        guard let c = activeController, let regex = Self.wordRegex else { return }
        let snapshot = c.text
        let docID = activeID
        let generation = c.generation
        DispatchQueue.global(qos: .utility).async {
            let count = regex.numberOfMatches(in: snapshot, options: [],
                                              range: NSRange(location: 0, length: (snapshot as NSString).length))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.activeID == docID,
                      self.activeController?.generation == generation else { return }
                self.lastWordCount = count
                self.status.words = count
            }
        }
    }

    func refreshSymbols() {
        guard let d = activeDocument, let c = d.controller else {
            symbols = []
            return
        }
        let snapshot = c.text
        let language = d.language
        let docID = d.id
        let generation = c.generation
        DispatchQueue.global(qos: .utility).async {
            let found = LanguageRules.extractSymbols(from: snapshot, language: language)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.activeID == docID,
                      self.activeDocument?.language == language,
                      self.activeController?.generation == generation else { return }
                self.symbols = found
            }
        }
    }

    func jumpToSymbol(_ symbol: Symbol) {
        activeController?.jump(to: symbol.offset, length: symbol.length)
    }

    // MARK: Document property changes

    func setLanguage(_ language: Language, for document: Document, manual: Bool) {
        guard document.language != language || manual != document.languageIsManual else { return }
        document.language = language
        document.languageIsManual = manual
        document.controller?.highlightNow()
        if document.id == activeID { refreshSymbols() }
        plugins.emit(.languageChanged, [
            "language": language.id,
            "path": document.reportedPath as Any? ?? NSNull(),
        ])
        scheduleSessionSave()
    }

    func setLanguageManual(_ language: Language) {
        if let d = activeDocument { setLanguage(language, for: d, manual: true) }
    }

    func setEncoding(_ encoding: FileEncoding) {
        guard let d = activeDocument, d.encoding != encoding else { return }
        d.encoding = encoding
        d.isDirty = true
        showToast("Encoding set to \(encoding.displayName) — applied on save.")
        scheduleSessionSave()
    }

    func setLineEnding(_ eol: LineEnding) {
        guard let d = activeDocument, d.lineEnding != eol || d.hasMixedLineEndings else { return }
        d.lineEnding = eol
        d.hasMixedLineEndings = false
        d.isDirty = true
        showToast("Line endings set to \(eol.displayName) — applied on save.")
        scheduleSessionSave()
    }

    func setOverwriteMode(_ on: Bool) {
        guard overwriteMode != on else { return }
        overwriteMode = on
        for d in documents {
            d.controller?.textView.overwriteMode = on
        }
    }

    func toggleOverwrite() { setOverwriteMode(!overwriteMode) }

    private func applySettingsToEditors() {
        for d in documents {
            d.controller?.applySettings(settings)
        }
        refreshStatus()
    }

    // MARK: Find bar

    func showFindBar(focusReplace: Bool) {
        findBarVisible = true
        findFocusReplace = focusReplace
        findFocusToken = UUID()
    }

    func useSelectionForFind() {
        guard let c = activeController else { return }
        let sel = c.textView.selectedRange()
        guard sel.length > 0 else { return }
        findState.query = (c.text as NSString).substring(with: sel)
    }

    // MARK: Recents

    func addRecent(_ url: URL) {
        var r = recentFiles.filter { $0 != url.path }
        r.insert(url.path, at: 0)
        recentFiles = Array(r.prefix(12))
        AppProfile.defaults.set(recentFiles, forKey: Self.recentsKey)
    }

    func clearRecents() {
        recentFiles = []
        AppProfile.defaults.set(recentFiles, forKey: Self.recentsKey)
    }

    // MARK: Toasts

    /// Variable only so tests can shorten it.
    var toastSeconds = 3.5
    /// Variable only so tests can go back to the time before the window.
    var mainWindowHasAppeared = false

    /// Messages from startup, such as those about tabs that were not reopened, are only
    /// counted down from here, when they can be seen.
    func mainWindowAppeared() {
        guard !mainWindowHasAppeared else { return }
        mainWindowHasAppeared = true
        toasts.forEach(expire)
    }

    func showToast(_ text: String) {
        let toast = Toast(text: text)
        withAnimation { toasts.append(toast) }
        if mainWindowHasAppeared { expire(toast) }
    }

    private func expire(_ toast: Toast) {
        DispatchQueue.main.asyncAfter(deadline: .now() + toastSeconds) { [weak self] in
            _ = withAnimation { self?.toasts.removeAll { $0.id == toast.id } }
        }
    }

    // MARK: Plugin events

    func emitDocumentEvent(_ event: PluginEvent, _ document: Document) {
        plugins.emit(event, [
            "path": document.reportedPath as Any? ?? NSNull(),
            "language": document.language.id,
            "length": document.controller?.utf16Length ?? (document.pendingText as NSString).length,
        ])
    }

    func reloadPlugins() {
        plugins.reload()
        if let d = activeDocument { emitDocumentEvent(.documentOpened, d) }
    }

    // MARK: Session persistence

    private struct SessionDoc: Codable {
        var id: UUID?
        var path: String?
        /// The file a draft belongs to, which `path` may only link to, and how
        /// it looked then, so a change made while the app was closed is noticed.
        var target: String?
        var disk: DiskVersion?
        var draft: String?
        var cursor: Int
        /// One of the five values every build knows; see `FileEncoding.sessionForm`.
        var encoding: FileEncoding
        var noBOM: Bool?
        var eol: LineEnding
        var eolMixed: Bool?
        var language: Language?
        var dirty: Bool
        var bookmarks: [Int]?
    }

    private struct SessionState: Codable {
        var docs: [SessionDoc]
        var activeIndex: Int
        var sidebarVisible: Bool?
        var rightPanelVisible: Bool?
        var bottomPanelVisible: Bool?
    }

    func scheduleSessionSave() {
        sessionDebouncer.call { [weak self] in self?.saveSession() }
    }

    /// Debounced saves run every couple of seconds — persistence failures toast
    /// once per transition into the failing state, not per attempt (P2-07).
    private var sessionPersistenceFailing = false
    private var sessionPersistenceBlocked = false
    private let draftBackups = DraftBackups(directory: AppState.draftsDirectory)
    /// The session entry that goes with each document's latest draft file.
    private var draftEntries: [UUID: SessionDoc] = [:]
    /// Drafts the session file on disk points to.
    private var committedDrafts: Set<String> = []

    func saveSession() {
        guard !sessionPersistenceBlocked else { return }
        try? FileManager.default.createDirectory(at: Self.draftsDirectory, withIntermediateDirectories: true)
        var failures: [String] = []
        var docs: [SessionDoc] = []
        for d in documents {
            let text = d.currentText
            // A discarded (clean) untitled buffer with content was explicitly dropped.
            if d.url == nil && !d.isDirty && !text.isEmpty { continue }
            var entry = SessionDoc(id: d.id,
                                   path: d.url?.path,
                                   target: d.file?.path,
                                   disk: d.disk,
                                   draft: nil,
                                   cursor: d.controller?.caretOffset ?? d.pendingCursor,
                                   encoding: d.encoding.sessionForm.encoding,
                                   noBOM: d.encoding.sessionForm.noBOM,
                                   eol: d.lineEnding,
                                   eolMixed: d.hasMixedLineEndings,
                                   language: d.languageIsManual ? d.language : nil,
                                   dirty: d.isDirty,
                                   bookmarks: d.lineMarkers.bookmarks.isEmpty
                                       ? nil : d.lineMarkers.bookmarks.sorted())
            if d.isDirty {
                // A new name each time: until the index below is saved, the one on
                // disk still describes the previous draft.
                let name = "\(d.id.uuidString)-\(UUID().uuidString).txt"
                do {
                    try draftBackups.write(text, named: name)
                    entry.draft = name
                    draftEntries[d.id] = entry
                } catch {
                    failures.append("draft for \(d.displayName): \(error.localizedDescription)")
                    if let previous = draftEntries[d.id], let draft = previous.draft,
                       FileManager.default.fileExists(atPath: Self.draftsDirectory.appendingPathComponent(draft).path) {
                        // This cycle's write failed; keep the previous backup, with the
                        // file, encoding and endings it was made with. The document may
                        // have moved to another file since.
                        entry = previous
                    }
                }
            }
            docs.append(entry)
        }
        let active = docs.firstIndex { $0.id == activeID } ?? 0
        let state = SessionState(docs: docs,
                                 activeIndex: active,
                                 sidebarVisible: sidebarVisible,
                                 rightPanelVisible: rightPanelVisible,
                                 bottomPanelVisible: bottomPanelVisible)
        var sessionCommitted = false
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: Self.sessionURL, options: .atomic)
            sessionCommitted = true
        } catch {
            failures.append("session state: \(error.localizedDescription)")
        }
        // Prune strays LAST, keeping every draft that the committed session or
        // this attempt names; keyed off dirty membership —
        // not off which draft writes succeeded this cycle — so neither a
        // transient draft-write failure nor a failed session commit can
        // delete a backup something on disk still points to.
        // After a failed commit only drafts from earlier failed attempts go, so
        // retries do not pile up.
        let current = Set(docs.compactMap(\.draft))
        if sessionCommitted { committedDrafts = current }
        do { try draftBackups.prune(keeping: committedDrafts.union(current)) }
        catch { failures.append("draft cleanup: \(error.localizedDescription)") }
        if failures.isEmpty {
            sessionPersistenceFailing = false
        } else {
            NSLog("[NoteClarity] session persistence failed: %@", failures.joined(separator: "; "))
            if !sessionPersistenceFailing {
                sessionPersistenceFailing = true
                showToast("Could not save session backups — unsaved work is at risk. (\(failures[0]))")
            }
        }
    }

    func restoreSession() {
        sessionPersistenceBlocked = false
        if Self.isAbsent(Self.sessionURL) { return }
        guard let data = try? Data(contentsOf: Self.sessionURL) else {
            sessionPersistenceBlocked = true
            showToast("Previous session could not be read. Session backups are paused to preserve it.")
            return
        }
        guard let state = try? JSONDecoder().decode(SessionState.self, from: data) else {
            // Malformed is not the same as absent (P2-07): quarantine the bytes
            // for post-mortem instead of silently starting fresh over them.
            let quarantine = Self.sessionURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
            do {
                try FileManager.default.moveItem(at: Self.sessionURL, to: quarantine)
                showToast("Previous session was unreadable — preserved as \(quarantine.lastPathComponent). Drafts are retained for recovery.")
            } catch {
                sessionPersistenceBlocked = true
                showToast("Previous session could not be preserved. Session backups are paused to protect it.")
            }
            return
        }

        committedDrafts.formUnion(state.docs.compactMap(\.draft))
        // Looked up for every entry before any is opened, so that no tab takes a file
        // that another one recognises as its own.
        let ownFiles = state.docs.map(ownFile(of:))
        let claimed = ownFiles.compactMap { $0?.identity }
        var active: Document?
        var notices: [(id: UUID, text: String)] = []
        for (index, entry) in state.docs.enumerated() {
            var document: Document?
            var draftText: String?
            if let name = entry.draft {
                do { draftText = try draftBackups.read(name) }
                catch { showToast("Could not restore draft \(name). Existing draft files are retained for recovery.") }
            }
            if let draft = draftText {
                let url = entry.path.map { URL(fileURLWithPath: $0) }
                document = Document(url: url,
                                    text: LineEnding.normalizeToLF(draft),
                                    encoding: FileEncoding(sessionEncoding: entry.encoding, noBOM: entry.noBOM),
                                    lineEnding: entry.eol,
                                    language: entry.language ?? Language.detect(url: url, firstLine: draft.prefix(300).components(separatedBy: "\n").first ?? ""),
                                    id: entry.id ?? UUID())
                document?.isDirty = true
                // Sessions from before the field existed say nothing, so look at the file.
                document?.hasMixedLineEndings = entry.eolMixed ?? url.flatMap { try? TextFileReader.read($0) }
                    .map { LineEnding.isMixed(in: FileEncoding.decode($0).text) } ?? false
                if let target = entry.target {
                    document?.bind(to: URL(fileURLWithPath: target), disk: entry.disk)
                } else if let url, let file = try? FileSaver.target(of: url) {
                    // Which version this draft came from is unknown, so ask before saving.
                    document?.bind(to: file, disk: nil)
                }
                if let document { draftEntries[document.id] = entry }
            } else if let path = entry.path {
                guard let (snapshot, url, notice) = reopen(entry, named: URL(fileURLWithPath: path),
                                                           own: ownFiles[index], claimed: claimed) else { continue }
                let decoded = FileEncoding.decode(snapshot.data)
                if decoded.hadDecodingErrors {
                    showToast("\(url.lastPathComponent) contained bytes invalid in its declared encoding — recovered as \(decoded.encoding.displayName).")
                }
                let eol = LineEnding.detect(in: decoded.text, default: settings.defaultLineEnding)
                let text = LineEnding.normalizeToLF(decoded.text)
                let firstLine = text.prefix(300).components(separatedBy: "\n").first ?? ""
                document = Document(url: url,
                                    text: text,
                                    encoding: decoded.encoding,
                                    lineEnding: eol,
                                    language: entry.language ?? Language.detect(url: url, firstLine: firstLine),
                                    id: entry.id ?? UUID())
                document?.bind(to: snapshot.file, disk: snapshot.disk)
                document?.hasMixedLineEndings = LineEnding.isMixed(in: decoded.text)
                if let document, let notice { notices.append((document.id, notice)) }
            } else {
                document = Document(url: nil, text: "",
                                    encoding: FileEncoding(sessionEncoding: entry.encoding, noBOM: entry.noBOM),
                                    lineEnding: entry.eol,
                                    language: entry.language ?? .plaintext,
                                    id: entry.id ?? UUID())
            }
            if let document {
                if entry.language != nil { document.languageIsManual = true }
                document.pendingCursor = entry.cursor
                document.lineMarkers.bookmarks = Set(entry.bookmarks ?? [])
                // A draft can hold a carriage return, as the buffer can. Its text was
                // converted above, so its positions move to the same text. A bookmark on a
                // line the draft does not have points at nothing and is dropped.
                if let draft = draftText, draft.utf16.contains(0x0D) {
                    document.pendingCursor = LineEnding.offsetAfterNormalizing(entry.cursor, in: draft)
                    let numbers = LineEnding.lineNumbersAfterNormalizing(draft)
                    document.lineMarkers.bookmarks = Set((entry.bookmarks ?? []).compactMap {
                        numbers.indices.contains($0) ? numbers[$0] : nil
                    })
                }
                guard makeRoom(for: document) else { continue }
                documents.append(document)
                if index == state.activeIndex { active = document }
                if document.url != nil { startWatching(document) }
            }
        }

        sidebarVisible = state.sidebarVisible ?? true
        rightPanelVisible = state.rightPanelVisible ?? false
        bottomPanelVisible = state.bottomPanelVisible ?? false

        // Said only now, because a draft of the same file takes the place of such a tab.
        for notice in notices where documents.contains(where: { $0.id == notice.id }) { showToast(notice.text) }

        // By document, because entries that were skipped shift the positions.
        if let active, documents.contains(where: { $0.id == active.id }) {
            activate(active)
        } else if !documents.isEmpty {
            let idx = min(max(0, state.activeIndex), documents.count - 1)
            activate(documents[idx])
        }
    }

    /// The file an entry had, if its opened name or its recorded path still leads there.
    /// nil also when the session did not record the file and its version.
    private func ownFile(of entry: SessionDoc) -> (file: URL, identity: FileIdentity)? {
        guard let path = entry.path, let target = entry.target, let recorded = entry.disk?.stamp else { return nil }
        for place in [path, target] {
            if let file = try? FileSaver.target(of: URL(fileURLWithPath: place)),
               let stamp = try? FileStamp.of(file), stamp.identity == recorded.identity {
                return (file, stamp.identity)
            }
        }
        // A disk can get another device number when it is mounted again. Then the inode is
        // enough, but only if the recorded path still resolves to exactly itself.
        guard let file = try? FileSaver.target(of: URL(fileURLWithPath: target)), isSamePath(file.path, target),
              let stamp = try? FileStamp.of(file), stamp.inode == recorded.inode else { return nil }
        return (file, stamp.identity)
    }

    /// Byte for byte, because Swift counts two spellings of an accented letter as equal
    /// and a disk need not.
    private func isSamePath(_ a: String, _ b: String) -> Bool {
        a.utf8.elementsEqual(b.utf8)
    }

    /// Reads the file for a tab without a draft. Also returns the name the tab gets, and what
    /// to tell the user if the tab stays. The file is the tab's own wherever it was found.
    /// Without one, it is a file saved anew at the same path, if the opened name still leads
    /// there. As for an open tab (`handleExternalChange`), one with other hard links or that
    /// belongs to another tab is a different file. nil, with a message, when there is neither.
    private func reopen(_ entry: SessionDoc, named url: URL, own: (file: URL, identity: FileIdentity)?,
                        claimed: [FileIdentity]) -> (TextFileReader.Snapshot, URL, String?)? {
        let name = url.lastPathComponent
        let unreadable = "Could not reopen \(name). Existing drafts are retained for recovery."
        // Without a recorded version (older sessions) nothing can be compared: by name.
        guard let target = entry.target, entry.disk != nil else {
            if let snapshot = try? TextFileReader.snapshot(url) { return (snapshot, url, nil) }
            showToast(unreadable)
            return nil
        }
        let named = try? FileSaver.target(of: url)
        var found = own
        let namedStamp = named.flatMap { try? FileStamp.of($0) }
        // The name must resolve to the recorded path itself. A resolved path has no links in it,
        // so none was put in place of the file or of a folder.
        if found == nil, let named, isSamePath(named.path, target),
           let stamp = namedStamp, stamp.links <= 1, !claimed.contains(stamp.identity) {
            found = (named, stamp.identity)
        }
        guard let found else {
            showToast("“\(name)” was not reopened: the file this tab had, \(target), was not found or is now a different one.")
            return nil
        }
        // Compared again, because it could be exchanged between the look and the read.
        guard let snapshot = try? TextFileReader.snapshot(found.file),
              snapshot.disk.stamp.identity == found.identity else {
            showToast(unreadable)
            return nil
        }
        if namedStamp?.identity == found.identity { return (snapshot, url, nil) }
        // The tab takes the file's own name, so that every command that uses the name
        // means the file the tab saves to.
        return (snapshot, snapshot.file.standardizedFileURL,   // the form open tabs are named in
                "“\(name)” no longer leads to the file this tab had open. Reopened that file: \(snapshot.file.path)")
    }

    /// Keeps one tab per file on restore without dropping unsaved text. False
    /// when the file is already open and `document` adds nothing to it.
    private func makeRoom(for document: Document) -> Bool {
        guard let file = document.file, let other = openDocument(for: file) else { return true }
        guard document.isDirty else { return false }
        if other.isDirty {
            showToast("Two unsaved versions of \(document.displayName) were restored; the second is now an untitled copy.")
            document.url = nil
            document.bind(to: nil, disk: nil)
        } else {
            other.fileWatcher = nil
            documents.removeAll { $0.id == other.id }
        }
        return true
    }

    // MARK: Termination

    func handleTermination() -> NSApplication.TerminateReply {
        // Applied only once nothing can cancel the quit any more.
        var discarded: [Document] = []
        let knownMissing = documentsKnownMissing()
        for d in documents where d.isDirty {
            activate(d)
            switch askSaveBeforeClosing(d) {
            case .save:
                guard saveBeforeClosing(d, knownMissing: knownMissing) else { return .terminateCancel }
            case .dontSave:
                discarded.append(d)
            case .cancel:
                return .terminateCancel
            }
        }
        for d in discarded { d.isDirty = false }
        saveSession()
        plugins.unloadAll()
        return .terminateNow
    }
}

// MARK: - Plugin host conformance

extension AppState: PluginHostContext {
    var activeEditor: EditorController? { activeController }
    var activeDoc: Document? { activeDocument }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    func pluginToast(_ text: String) { showToast(text) }

    func setDocumentLanguage(_ id: String) -> Bool {
        guard let lang = Language(rawValue: id) else { return false }
        setLanguageManual(lang)
        return true
    }

    func revealPanel(_ panel: PanelController) {
        switch panel.location {
        case .left:
            sidebarVisible = true
            selectedSidebarTab = .plugin(panel.id)
        case .right:
            rightPanelVisible = true
            selectedRightPanelID = panel.id
        case .bottom:
            bottomPanelVisible = true
            selectedBottomPanelID = panel.id
        }
    }

    func panelsChanged() {
        let right = plugins.panels(at: .right)
        if right.isEmpty {
            rightPanelVisible = false
            selectedRightPanelID = nil
        } else if selectedRightPanelID == nil || !right.contains(where: { $0.id == selectedRightPanelID }) {
            selectedRightPanelID = right.first?.id
        }
        let bottom = plugins.panels(at: .bottom)
        if bottom.isEmpty {
            bottomPanelVisible = false
            selectedBottomPanelID = nil
        } else if selectedBottomPanelID == nil || !bottom.contains(where: { $0.id == selectedBottomPanelID }) {
            selectedBottomPanelID = bottom.first?.id
        }
        if case .plugin(let pid) = selectedSidebarTab,
           !plugins.panels(at: .left).contains(where: { $0.id == pid }) {
            selectedSidebarTab = .functions
        }
    }
}
