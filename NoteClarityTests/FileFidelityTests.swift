import XCTest
@testable import NoteClarity

/// Saving and replacing must not change anything the user did not ask to change.
final class FileFidelityTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalConfirm: ((Document) -> Bool)!
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!
    private var originalAskReload: ((Document, Bool) -> Bool)!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("nc-fidelity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        originalConfirm = app.confirmMixedEndingsSave
        originalAskSave = app.askSaveBeforeClosing
        originalAskReload = app.askReload
    }

    override func tearDownWithError() throws {
        app.confirmMixedEndingsSave = originalConfirm
        app.askSaveBeforeClosing = originalAskSave
        app.askReload = originalAskReload
        app.setFindInSelection(false)
        for document in app.documents where document.url?.path.contains("nc-fidelity-") == true {
            document.isDirty = false
            app.requestClose(document)
        }
        try FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func link(_ name: String, to target: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: target)
        return url
    }

    private func open(_ url: URL) throws -> Document {
        app.open(urls: [url])
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.lastPathComponent != url.lastPathComponent, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let document = try XCTUnwrap(app.activeDocument)
        XCTAssertEqual(document.url?.lastPathComponent, url.lastPathComponent)
        return document
    }

    private func edit(_ document: Document, to text: String) throws {
        try XCTUnwrap(document.controller).replaceAllUndoable(text)
    }

    private func bytes(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
    private func isLink(_ url: URL) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil }

    // MARK: P2-01 links and metadata

    func testSavingThroughASymlinkUpdatesTheRealFileAndKeepsTheLink() throws {
        let real = try file("real.txt", "old")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(link)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(real), "new")
        XCTAssertTrue(isLink(link))
    }

    func testSavingThroughALinkWhoseTargetIsGoneRecreatesTheTarget() throws {
        let real = try file("real.txt", "old")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(link)
        try FileManager.default.removeItem(at: real)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertTrue(isLink(link))
        XCTAssertEqual(try? bytes(real), "new")
    }

    func testSavingAHardLinkedFileUpdatesBothNames() throws {
        let first = try file("first.txt", "old")
        let second = folder.appendingPathComponent("second.txt")
        try FileManager.default.linkItem(at: first, to: second)
        let document = try open(first)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(first), "new")
        XCTAssertEqual(try bytes(second), "new")
    }

    func testSavingKeepsExtendedAttributesAndPermissions() throws {
        let url = try file("tagged.txt", "old")
        XCTAssertEqual(setxattr(url.path, "com.example.tag", "v", 1, 0, 0), 0)
        XCTAssertEqual(chmod(url.path, 0o640), 0)
        let document = try open(url)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "new")
        XCTAssertEqual(tag(url), "v")
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o640)
    }

    func testOpeningALinkAndItsTargetGivesOneTab() throws {
        let real = try file("real.txt", "text")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(real)
        _ = try open(file("other.txt", "other"))
        app.open(urls: [link])
        waitUntil { self.app.activeDocument?.url?.lastPathComponent != "other.txt" }
        XCTAssertEqual(app.activeDocument?.id, document.id)
        XCTAssertEqual(openTabs, 2)
    }

    func testOpeningBothNamesOfAHardLinkedFileGivesOneTab() throws {
        let first = try file("first.txt", "text")
        let second = folder.appendingPathComponent("second.txt")
        try FileManager.default.linkItem(at: first, to: second)
        let document = try open(first)
        _ = try open(file("other.txt", "other"))
        app.open(urls: [second])
        waitUntil { self.app.activeDocument?.url?.lastPathComponent != "other.txt" }
        XCTAssertEqual(app.activeDocument?.id, document.id)
        XCTAssertEqual(openTabs, 2)
    }

    func testALinkRedirectedWhileOpenStillSavesToTheFileThatWasOpened() throws {
        let january = try file("january.txt", "jan")
        let february = try file("february.txt", "feb")
        let current = try link("current.txt", to: "january.txt")
        let document = try open(current)
        try edit(document, to: "jan edited")
        try FileManager.default.removeItem(at: current)
        try FileManager.default.createSymbolicLink(atPath: current.path, withDestinationPath: "february.txt")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(january), "jan edited")
        XCTAssertEqual(try bytes(february), "feb")
    }

    /// The read runs in the background and the tab appears on the main thread;
    /// blocking the main thread in between makes the window for a redirect certain.
    func testALinkRedirectedBetweenReadingAndOpeningSavesToTheFileThatWasRead() throws {
        let january = try file("january.txt", "jan")
        let february = try file("february.txt", "feb")
        let current = try link("current.txt", to: "january.txt")
        app.open(urls: [current])
        Thread.sleep(forTimeInterval: 0.5)
        try redirect(current, to: "february.txt")
        waitUntil { self.app.activeDocument?.url?.lastPathComponent == "current.txt" }
        let document = try XCTUnwrap(app.activeDocument)
        XCTAssertEqual(document.currentText, "jan")
        try edit(document, to: "jan edited")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(january), "jan edited")
        XCTAssertEqual(try bytes(february), "feb")
    }

    private func redirect(_ link: URL, to target: String) throws {
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target)
    }

    /// Log rotation: the opened file is renamed and a new one takes its path.
    func testADifferentFileUnderTheSamePathIsNotOverwrittenWithoutAsking() throws {
        let log = try file("app.log", "old log")
        let document = try open(log)
        try edit(document, to: "old log edited")
        try FileManager.default.moveItem(at: log, to: folder.appendingPathComponent("app.log.1"))
        try Data("fresh log".utf8).write(to: log)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return true }
        _ = app.save(document)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(log), "fresh log")
        XCTAssertEqual(document.currentText, "fresh log")
    }

    func testAnUnseenOutsideEditIsNotOverwrittenWithoutAsking() throws {
        let url = try file("shared.txt", "base")
        let document = try open(url)
        try edit(document, to: "mine")
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("theirs!".utf8))
        try handle.close()
        var asked = 0
        app.askReload = { _, _ in asked += 1; return false }
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(url), "mine")
    }

    func testRedirectingALinkChangesNothingAboutTheOpenDocument() throws {
        let january = try file("january.txt", "a\r\nb\n")
        _ = try file("february.txt", "x\n")
        let current = try link("current.txt", to: "january.txt")
        let document = try open(current)
        try edit(document, to: "x\n")
        try redirect(current, to: "february.txt")
        app.askReload = { _, _ in false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertTrue(document.hasMixedLineEndings)
        app.confirmMixedEndingsSave = { _ in true }
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(january), "x\r\n")
        XCTAssertEqual(try bytes(folder.appendingPathComponent("february.txt")), "x\n")
    }

    func testSaveAsDoesNotOverwriteAFileThatAppearedDuringItsQuestions() throws {
        let document = try open(file("mixed.txt", "a\r\nb\n"))
        let export = folder.appendingPathComponent("export.txt")
        app.confirmMixedEndingsSave = { _ in
            try? Data("important".utf8).write(to: export)
            return true
        }
        XCTAssertFalse(app.saveAs(document, to: export))
        XCTAssertEqual(try bytes(export), "important")
        XCTAssertEqual(document.url?.lastPathComponent, "mixed.txt")
    }

    func testSaveAsReplacesTheFileThePanelConfirmed() throws {
        let document = try open(file("source.txt", "text"))
        let existing = try file("existing.txt", "older")
        XCTAssertTrue(app.saveAs(document, to: existing))
        XCTAssertEqual(try bytes(existing), "text")
        XCTAssertEqual(document.url?.lastPathComponent, "existing.txt")
        try edit(document, to: "text 2")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(existing), "text 2")
    }

    /// The new link leads to the same inode, so only the link itself gives it away.
    func testAFileReplacedByALinkToItselfKeepsTheLink() throws {
        let notes = try file("notes.txt", "old")
        let document = try open(notes)
        try edit(document, to: "new")
        let archive = folder.appendingPathComponent("archive.txt")
        try FileManager.default.moveItem(at: notes, to: archive)
        _ = try link("notes.txt", to: "archive.txt")
        XCTAssertTrue(app.save(document))
        XCTAssertTrue(isLink(notes))
        XCTAssertEqual(try bytes(archive), "new")
    }

    func testALinkOrLockAddedWhileTheSaveIsPreparedStopsIt() throws {
        let linked = try file("linked.txt", "old")
        let second = folder.appendingPathComponent("second.txt")
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: linked, expecting: FileStamp.of(linked)) {
            try? FileManager.default.linkItem(at: linked, to: second)
            return FileSaver.copyMetadata(from: $0, to: $1)
        })
        XCTAssertEqual(try bytes(linked), "old")
        XCTAssertEqual(try bytes(second), "old")

        let locked = try file("locked.txt", "old")
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: locked, expecting: FileStamp.of(locked)) {
            chmod(locked.path, 0o444)
            return FileSaver.copyMetadata(from: $0, to: $1)
        })
        XCTAssertEqual(try bytes(locked), "old")
    }

    func testASavedLinkThatWasRedirectedReportsTheFileThatWasWritten() throws {
        let january = try file("january.txt", "jan")
        _ = try file("february.txt", "feb")
        let current = try link("current.txt", to: "january.txt")
        let document = try open(current)
        XCTAssertEqual(document.reportedPath, current.path)
        try redirect(current, to: "february.txt")
        try edit(document, to: "jan edited")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(document.reportedPath.map { URL(fileURLWithPath: $0).lastPathComponent }, "january.txt")
        XCTAssertEqual(try bytes(january), "jan edited")
    }

    /// Swift strings call these two spellings of é equal; the files differ.
    func testAnOutsideChangeOfUnicodeSpellingIsSeen() throws {
        let url = try file("accent.txt", "caf\u{E9}")
        let document = try open(url)
        try Data("cafe\u{301}".utf8).write(to: url)
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(Array(document.currentText.utf8), Array("cafe\u{301}".utf8))
    }

    func testTouchingAFileUnderUnsavedEditsDoesNotAsk() throws {
        let url = try file("touched.txt", "same")
        let document = try open(url)
        try edit(document, to: "mine")
        try Data("same".utf8).write(to: url)
        app.askReload = { _, _ in XCTFail("the contents did not change"); return false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "mine")
    }

    /// Same bytes are not the same file: A's name now leads to B.
    func testANameThatNowLeadsToAnotherFileWithTheSameTextIsNotTakenOver() throws {
        for otherIsOpen in [true, false] {
            let a = try file("A-\(otherIsOpen).txt", "template")
            let b = try file("B-\(otherIsOpen).txt", "template")
            if otherIsOpen { _ = try open(b) }
            let document = try open(a)
            try edit(document, to: "edited A")
            try FileManager.default.moveItem(at: a, to: folder.appendingPathComponent("moved-\(otherIsOpen).txt"))
            _ = try link(a.lastPathComponent, to: b.lastPathComponent)
            var asked = 0
            app.askReload = { _, _ in asked += 1; return true }
            XCTAssertFalse(app.save(document))
            XCTAssertEqual(try bytes(b), "template")
            XCTAssertEqual(asked, otherIsOpen ? 0 : 1)
        }
    }

    /// Sync and restore tools can put back a file's old date.
    func testAnOutsideEditWithTheSameSizeAndDateIsStillSeen() throws {
        let url = try file("sync.txt", "a\nb\n")
        let document = try open(url)
        try edit(document, to: "mine\n")
        var before = stat()
        XCTAssertEqual(stat(url.path, &before), 0)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("a\rb\n".utf8))
        try handle.close()
        XCTAssertEqual(utimensat(AT_FDCWD, url.path, [before.st_atimespec, before.st_mtimespec], 0), 0)
        XCTAssertEqual(try FileStamp.of(url), FileStamp(before), "the stamp alone cannot tell")
        var asked = 0
        app.askReload = { _, _ in asked += 1; return false }
        app.confirmMixedEndingsSave = { _ in false }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(url), "a\rb\n")
    }

    func testATagAddedWhileTheSaveIsPreparedIsNotLost() throws {
        let url = try file("tagged.txt", "old")
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url)) {
            let copied = FileSaver.copyMetadata(from: $0, to: $1)
            XCTAssertEqual(setxattr(url.path, "com.example.tag", "v", 1, 0, 0), 0)
            return copied
        })
        XCTAssertEqual(try bytes(url), "old")
        XCTAssertEqual(tag(url), "v")
    }

    func testSaveAsOntoTheSameFileReviewsAnOutsideChangeFirst() throws {
        let url = try file("own.txt", "a\nb\n")
        let document = try open(url)
        try edit(document, to: "mine\n")
        try Data("x\r\ny\n".utf8).write(to: url)
        var asked = 0, askedToConvert = 0
        app.askReload = { _, _ in asked += 1; return false }
        app.confirmMixedEndingsSave = { _ in askedToConvert += 1; return false }
        XCTAssertFalse(app.saveAs(document, to: url))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(askedToConvert, 1)
        XCTAssertEqual(try bytes(url), "x\r\ny\n")
    }

    func testANameThatNoLongerExistsIsNotReportedToPlugins() throws {
        let real = try file("real.txt", "text")
        let links = folder.appendingPathComponent("links")
        try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
        let link = try link("links/current.txt", to: real.path)
        let document = try open(link)
        XCTAssertEqual(document.reportedPath, link.path)
        try FileManager.default.removeItem(at: links)
        try edit(document, to: "saved")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(real), "saved")
        XCTAssertEqual(document.reportedPath.map { URL(fileURLWithPath: $0).lastPathComponent }, "real.txt")
    }

    func testReloadFromDiskStillDiscardsEditsWhenTheFileDidNotChange() throws {
        let document = try open(file("revert.txt", "original"))
        try edit(document, to: "mine")
        var asked = 0
        app.askReload = { _, _ in asked += 1; return true }
        app.reloadActiveFromDisk()
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(document.currentText, "original")
        XCTAssertFalse(document.isDirty)
    }

    /// "Attributes unreadable" must not be mistaken for "no such file".
    func testAFileWhoseAttributesAreDeniedIsNotReplaced() throws {
        let url = try file("denied.txt", "old")
        let document = try open(url)
        try edit(document, to: "new")
        XCTAssertEqual(try chmodACL("+a", url), 0)
        defer { _ = try? chmodACL("-a", url) }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(try bytes(url), "old")
    }

    private func chmodACL(_ operation: String, _ url: URL, rule: String = "deny readattr") throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = [operation, "\(NSUserName()) \(rule)", url.path]
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    func testResolvingALinkWhoseTargetIsAlreadyMissing() throws {
        let link = try link("dangling.txt", to: "never-existed.txt")
        XCTAssertEqual(try FileSaver.target(of: link).lastPathComponent, "never-existed.txt")
        let loop = try self.link("loop.txt", to: "loop.txt")
        XCTAssertThrowsError(try FileSaver.target(of: loop))
    }

    /// `work/sub` is itself a link, so `sub/..` is not `work`.
    func testARelativeLinkThroughAnotherLinkSavesWhereTheSystemResolvesIt() throws {
        let fm = FileManager.default
        for name in ["work", "archive/current"] {
            try fm.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(atPath: folder.appendingPathComponent("work/sub").path,
                                  withDestinationPath: folder.appendingPathComponent("archive/current").path)
        let right = try file("archive/notes.txt", "right")
        let wrong = try file("work/notes.txt", "wrong")
        let link = try link("work/link.txt", to: "sub/../notes.txt")
        let document = try open(link)
        XCTAssertEqual(document.currentText, "right")
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(right), "new")
        XCTAssertEqual(try bytes(wrong), "wrong")

        try fm.removeItem(at: right)
        try edit(document, to: "again")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try? bytes(right), "again")
        XCTAssertEqual(try bytes(wrong), "wrong")
    }

    func testAReadOnlyFileIsNotReplaced() throws {
        let url = try file("locked.txt", "old")
        XCTAssertEqual(chmod(url.path, 0o444), 0)
        let document = try open(url)
        try edit(document, to: "new")
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(try bytes(url), "old")
        XCTAssertTrue(document.isDirty)
    }

    func testWhenMetadataCannotBeCopiedTheSaveStillKeepsIt() throws {
        let url = try file("tagged.txt", "old")
        XCTAssertEqual(setxattr(url.path, "com.example.tag", "v", 1, 0, 0), 0)
        var attempts = 0
        _ = try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url), copyMetadata: { _, _ in attempts += 1; return false })
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(try bytes(url), "new")
        XCTAssertEqual(tag(url), "v")
    }

    private func tag(_ url: URL) -> String? {
        var value = [UInt8](repeating: 0, count: 8)
        let length = getxattr(url.path, "com.example.tag", &value, value.count, 0, 0)
        return length < 0 ? nil : String(decoding: value.prefix(length), as: UTF8.self)
    }

    private var openTabs: Int { app.documents.filter { $0.url?.path.contains("nc-fidelity-") == true }.count }

    private func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(condition(), "timed out")
    }

    // MARK: What a save checked is what it writes

    /// Writes other bytes of the same length and puts the old dates back.
    private func editKeepingSizeAndDate(_ url: URL, to text: String) throws {
        var before = stat()
        XCTAssertEqual(stat(url.path, &before), 0)
        XCTAssertEqual(Int(before.st_size), text.utf8.count)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
        XCTAssertEqual(utimensat(AT_FDCWD, url.path, [before.st_atimespec, before.st_mtimespec], 0), 0)
    }

    func testAHardLinkToAFileOpenInAnotherTabIsNotTakenOver() throws {
        let a = try file("A.txt", "template")
        let b = try file("B.txt", "template")
        let other = try open(b)
        let document = try open(a)
        try edit(document, to: "edited A")
        try FileManager.default.moveItem(at: a, to: folder.appendingPathComponent("moved.txt"))
        try FileManager.default.linkItem(at: b, to: a)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return false }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(try bytes(b), "template")
        XCTAssertEqual(other.currentText, "template")
        XCTAssertEqual(asked, 0)
        XCTAssertTrue(document.isDirty)
    }

    func testACleanDocumentIsNotSwitchedToAnotherFileWithoutAsking() throws {
        let a = try file("clean.txt", "one")
        _ = try file("elsewhere.txt", "two")
        let document = try open(a)
        try FileManager.default.moveItem(at: a, to: folder.appendingPathComponent("clean-moved.txt"))
        _ = try link("clean.txt", to: "elsewhere.txt")
        XCTAssertTrue(app.settings.autoReloadCleanDocuments)
        XCTAssertFalse(document.isDirty)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return true }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(asked, 1)
    }

    func testTheQuestionAboutADifferentFileNamesIt() throws {
        let document = try open(file("named.txt", "one"))
        let elsewhere = URL(fileURLWithPath: "/tmp/elsewhere/other.txt")
        let alert = AppState.reloadAlert(for: document, textChanged: true, leadsTo: elsewhere)
        XCTAssertTrue((alert.messageText + alert.informativeText).contains(elsewhere.path))
    }

    func testAnOutsideEditMadeWhileTheSaveAsksIsNotOverwritten() throws {
        let url = try file("asked.txt", "a\r\nb\n")
        let document = try open(url)
        try edit(document, to: "mine\n")
        app.confirmMixedEndingsSave = { _ in
            try? self.editKeepingSizeAndDate(url, to: "x\r\ny\n")
            return true
        }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(try bytes(url), "x\r\ny\n")
        XCTAssertTrue(document.isDirty)
    }

    func testSaveAsDoesNotOverwriteAnEditMadeToItsDestinationWhileItAsks() throws {
        let document = try open(file("mixed-source.txt", "a\r\nb\n"))
        let existing = try file("chosen.txt", "older")
        app.confirmMixedEndingsSave = { _ in
            try? self.editKeepingSizeAndDate(existing, to: "newer")
            return true
        }
        XCTAssertFalse(app.saveAs(document, to: existing))
        XCTAssertEqual(try bytes(existing), "newer")
        XCTAssertEqual(document.url?.lastPathComponent, "mixed-source.txt")
    }

    func testSaveAsOntoTheOwnFileOfADraftWhoseFolderCameBackAsksFirst() throws {
        let away = folder.appendingPathComponent("gone"), home = folder.appendingPathComponent("back")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let document = try restoredDraft(named: "back/note.txt", legacy: true) { _ in
            try FileManager.default.moveItem(at: home, to: away)
        }
        try FileManager.default.moveItem(at: away, to: home)
        let note = home.appendingPathComponent("note.txt")
        var askedReload = 0, askedMixed = 0
        app.askReload = { _, _ in askedReload += 1; return false }
        app.confirmMixedEndingsSave = { _ in askedMixed += 1; return false }
        XCTAssertFalse(app.saveAs(document, to: note))
        XCTAssertEqual(askedReload, 1)
        XCTAssertEqual(askedMixed, 1)
        XCTAssertEqual(try bytes(note), "a\r\nb\r\nc\nd\n")
    }

    func testANewFileIsNotCreatedInAFolderSwappedWhileTheSaveAsks() throws {
        let document = try open(file("private.txt", "a\r\nb\n"))
        let export = folder.appendingPathComponent("export"), shared = folder.appendingPathComponent("shared")
        try FileManager.default.createDirectory(at: export, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        app.confirmMixedEndingsSave = { _ in
            try? FileManager.default.moveItem(at: export, to: self.folder.appendingPathComponent("export-old"))
            try? FileManager.default.createSymbolicLink(atPath: export.path, withDestinationPath: "shared")
            return true
        }
        XCTAssertFalse(app.saveAs(document, to: export.appendingPathComponent("report.txt")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: shared.appendingPathComponent("report.txt").path))
        XCTAssertEqual(document.url?.lastPathComponent, "private.txt")
    }

    func testAnInPlaceSaveWhoseFileWasReplacedMeanwhileFails() throws {
        let url = try file("twin.txt", "old")
        try FileManager.default.linkItem(at: url, to: folder.appendingPathComponent("twin-2.txt"))
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url), duringInPlaceWrite: {
            try? FileManager.default.removeItem(at: url)
            try? Data("theirs".utf8).write(to: url)
        }))
        XCTAssertEqual(try bytes(url), "theirs")
    }

    func testAHardLinkToAnUnopenedFileIsAskedAbout() throws {
        let a = try file("H.txt", "template")
        let b = try file("unopened.txt", "template")
        let document = try open(a)
        try edit(document, to: "edited H")
        try FileManager.default.moveItem(at: a, to: folder.appendingPathComponent("H-moved.txt"))
        try FileManager.default.linkItem(at: b, to: a)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return true }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(b), "template")
    }

    func testACleanDocumentWhosePathBecameAHardLinkIsNotReloadedWithoutAsking() throws {
        let a = try file("clean-hard.txt", "one")
        let b = try file("two.txt", "two")
        let document = try open(a)
        try FileManager.default.moveItem(at: a, to: folder.appendingPathComponent("clean-hard-moved.txt"))
        try FileManager.default.linkItem(at: b, to: a)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(document.currentText, "one")
    }

    /// Another program saving a new file over the old one is the ordinary case.
    func testACleanDocumentStillReloadsAFileReplacedAtItsPath() throws {
        let a = try file("replaced.txt", "one")
        let document = try open(a)
        try Data("two".utf8).write(to: a, options: .atomic)
        app.askReload = { _, _ in XCTFail("an ordinary replacement needs no question"); return false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(document.currentText, "two")
    }

    func testSaveAsOntoTheDocumentsOwnMovedFileReviewsItFirst() throws {
        let a = try file("own.txt", "a\nb\n")
        let document = try open(a)
        try edit(document, to: "mine\n")
        let moved = folder.appendingPathComponent("own-moved.txt")
        try FileManager.default.moveItem(at: a, to: moved)
        let handle = try FileHandle(forWritingTo: moved)
        try handle.write(contentsOf: Data("a\r\nb\n".utf8))
        try handle.close()
        var askedReload = 0, askedMixed = 0
        app.askReload = { _, _ in askedReload += 1; return false }
        app.confirmMixedEndingsSave = { _ in askedMixed += 1; return false }
        XCTAssertFalse(app.saveAs(document, to: moved))
        XCTAssertEqual(askedReload, 1)
        XCTAssertEqual(askedMixed, 1)
        XCTAssertEqual(try bytes(moved), "a\r\nb\n")
    }

    func testSaveDoesNotCreateTheFileInAFolderSwappedWhileItAsks() throws {
        let current = folder.appendingPathComponent("current")
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        let report = current.appendingPathComponent("report.txt")
        try Data("old".utf8).write(to: report)
        let document = try open(report)
        try edit(document, to: "mine")
        try Data("theirs".utf8).write(to: report)
        app.askReload = { _, _ in
            try? FileManager.default.moveItem(at: current, to: self.folder.appendingPathComponent("current-old"))
            try? FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
            return false
        }
        XCTAssertFalse(app.save(document))
        XCTAssertFalse(FileManager.default.fileExists(atPath: report.path))
        XCTAssertTrue(document.isDirty)
    }

    func testAnInPlaceSaveThatDoesNotHoldItsBytesAfterwardsFails() throws {
        let url = try file("pair.txt", "old")
        let twin = folder.appendingPathComponent("pair-2.txt")
        try FileManager.default.linkItem(at: url, to: twin)
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url), duringInPlaceWrite: {
            guard let handle = try? FileHandle(forWritingTo: twin) else { return }
            try? handle.write(contentsOf: Data("xxx".utf8))
            try? handle.close()
        })) { error in
            guard case FileSaver.SaveError.lost = error else { return XCTFail("\(error)") }
        }
    }

    func testAnInPlaceSaveThatCannotBeCheckedAfterwardsCountsAsLost() throws {
        let inner = folder.appendingPathComponent("inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let url = inner.appendingPathComponent("pair.txt")
        try Data("old".utf8).write(to: url)
        try FileManager.default.linkItem(at: url, to: folder.appendingPathComponent("outer-pair.txt"))
        defer { chmod(inner.path, 0o755) }
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url), duringInPlaceWrite: {
            chmod(inner.path, 0)
        })) { error in
            guard case FileSaver.SaveError.lost = error else { return XCTFail("\(error)") }
        }
    }

    func testAFileDeniedWritingWhileTheSaveIsStagedIsNotReplaced() throws {
        let url = try file("staged.txt", "old")
        defer { _ = try? chmodACL("-a", url, rule: "deny write") }
        XCTAssertThrowsError(try FileSaver.write(Data("new".utf8), to: url, expecting: FileStamp.of(url), afterStaging: {
            XCTAssertEqual(try? self.chmodACL("+a", url, rule: "deny write"), 0)
        }))
        XCTAssertEqual(try bytes(url), "old")
    }

    /// Codex round 7, finding 5.
    func testOpeningAFileThatWasMovedFollowsIt() throws {
        let a = try file("before.txt", "one")
        let document = try open(a)
        let b = folder.appendingPathComponent("after.txt")
        try FileManager.default.moveItem(at: a, to: b)
        app.open(urls: [b])
        waitUntil { document.url?.lastPathComponent == "after.txt" }
        XCTAssertEqual(openTabs, 1)
        try edit(document, to: "two")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(b), "two")
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    }

    /// Codex round 7, finding 4.
    func testCancellingSaveAsLeavesTheDocumentWithItsOwnFile() throws {
        let a = try file("kept.txt", "a\r\nb\n")
        let document = try open(a)
        try edit(document, to: "mine\n")
        let b = folder.appendingPathComponent("kept-link.txt")
        try FileManager.default.linkItem(at: a, to: b)
        app.confirmMixedEndingsSave = { _ in false }
        XCTAssertFalse(app.saveAs(document, to: b))
        try FileManager.default.removeItem(at: b)
        app.confirmMixedEndingsSave = { _ in true }
        XCTAssertTrue(app.save(document))
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))
        XCTAssertTrue(try bytes(a).contains("mine"))
    }

    /// P2-08: the review of the moved file must not leave its answer on the document.
    func testAFailedSaveAsDoesNotSwitchOffTheMixedEndingsQuestion() throws {
        let mixed = "a\r\nb\n"
        let a = try file("flag.txt", mixed)
        let document = try open(a)
        try edit(document, to: "mine\n")
        let b = folder.appendingPathComponent("flag-moved.txt")
        try FileManager.default.moveItem(at: a, to: b)
        let handle = try FileHandle(forWritingTo: b)
        try handle.write(contentsOf: Data("a\nb\n".utf8))
        try handle.truncate(atOffset: 4)
        try handle.close()
        XCTAssertEqual(chmod(b.path, 0o444), 0)
        app.askReload = { _, _ in false }
        var askedMixed = 0
        app.confirmMixedEndingsSave = { _ in askedMixed += 1; return false }
        XCTAssertFalse(app.saveAs(document, to: b))
        XCTAssertEqual(askedMixed, 0, "the moved file has one ending, and it is read-only")
        try Data(mixed.utf8).write(to: a)
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(askedMixed, 1)
        XCTAssertEqual(try bytes(a), mixed)
    }

    /// P2-09: the name is another open tab's, so neither tab is shown as the opened file,
    /// and the tab at that name cannot save over the moved file.
    func testOpeningANameAnotherTabsFileWasMovedOntoIsRefused() throws {
        let a = try file("mover.txt", "from A")
        let b = try file("target.txt", "from B")
        let first = try open(a)
        let second = try open(b)
        let third = try open(file("bystander.txt", "x"))
        XCTAssertEqual(rename(a.path, b.path), 0)
        app.askReload = { _, _ in XCTFail("nothing is asked when the name is refused"); return false }
        let earlier = Set(app.toasts.map(\.id))
        app.open(urls: [b])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(app.activeDocument?.id, third.id)
        XCTAssertEqual(first.file?.lastPathComponent, "mover.txt")
        XCTAssertEqual(first.url?.lastPathComponent, "mover.txt")
        XCTAssertEqual(first.currentText, "from A")
        XCTAssertEqual(second.file?.lastPathComponent, "target.txt")
        XCTAssertEqual(second.url?.lastPathComponent, "target.txt")
        XCTAssertEqual(second.currentText, "from B")
        XCTAssertTrue(app.toasts.contains { !earlier.contains($0.id) && $0.text.contains("Close one of the two tabs") },
                      "the user is told why nothing opened")
        // An untitled document's Save would open a panel.
        guard second.url != nil else { return }
        try edit(second, to: "B edited")
        XCTAssertFalse(app.save(second))
        XCTAssertEqual(try bytes(b), "from A")
    }

    /// P2-09: a hard link put back at the old name does not get the moved file's tab shown
    /// for a name another tab holds.
    func testOpeningAHeldNameIsRefusedWhenTheOldNameIsAHardLink() throws {
        let a = try file("hard-a.txt", "from A")
        let b = try file("hard-b.txt", "from B")
        let first = try open(a)
        let second = try open(b)
        let third = try open(file("hard-other.txt", "x"))
        XCTAssertEqual(rename(a.path, b.path), 0)
        XCTAssertEqual(Darwin.link(b.path, a.path), 0)
        app.askReload = { _, _ in XCTFail("nothing is asked when the name is refused"); return false }
        let earlier = Set(app.toasts.map(\.id))
        app.open(urls: [b])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(app.activeDocument?.id, third.id)
        XCTAssertEqual(first.file?.lastPathComponent, "hard-a.txt")
        XCTAssertEqual(second.file?.lastPathComponent, "hard-b.txt")
        XCTAssertTrue(app.toasts.contains { !earlier.contains($0.id) && $0.text.contains("Close one of the two tabs") })
    }

    /// P2-09: a tab that takes the name while the follow's question is open stops the follow,
    /// so two tabs are never bound to one path.
    func testAFollowIsAbandonedWhenAnotherTabTakesTheNameDuringTheQuestion() throws {
        let a = try file("race-a.txt", "from A")
        let b = try file("race-b.txt", "from B")
        let first = try open(a)
        let second = try open(b)
        let third = try open(file("race-other.txt", "x"))
        try edit(first, to: "first's edit")
        let handle = try FileHandle(forWritingTo: a)
        try handle.write(contentsOf: Data("changed A".utf8))
        try handle.close()
        let c = folder.appendingPathComponent("race-c.txt")
        XCTAssertEqual(rename(a.path, c.path), 0)
        var asked = 0
        app.askReload = { _, _ in
            asked += 1
            XCTAssertEqual(rename(b.path, c.path), 0)
            XCTAssertEqual(symlink(c.path, b.path), 0)
            self.app.recheckAllDocumentsForExternalChanges()
            return false
        }
        let earlier = Set(app.toasts.map(\.id))
        app.open(urls: [c])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(asked, 1)
        XCTAssertTrue(app.toasts.contains { !earlier.contains($0.id) && $0.text.contains("could not follow") })
        XCTAssertEqual(second.file?.lastPathComponent, "race-c.txt", "the other tab took the file at that name")
        XCTAssertEqual(first.file?.lastPathComponent, "race-a.txt")
        XCTAssertEqual(first.url?.lastPathComponent, "race-a.txt")
        XCTAssertEqual(first.currentText, "first's edit")
        XCTAssertEqual(app.activeDocument?.id, third.id)
    }

    /// P2-08: a recheck that arrives while a save's question is open waits until the save
    /// ends, so no other tab can take over the file the saving document read meanwhile.
    func testARecheckDuringASaveQuestionWaitsUntilTheSaveEnds() throws {
        let a = try file("dup-a.txt", "template\n")
        let b = try file("dup-b.txt", "template\n")
        let second = try open(b)
        let first = try open(a)
        _ = try open(file("dup-other.txt", "x"))
        try edit(first, to: "first's edit\n")
        try edit(second, to: "second's edit\n")
        XCTAssertEqual(rename(a.path, b.path), 0)
        try Data("x\r\ny\n".utf8).write(to: a)
        app.askReload = { _, _ in false }
        let read = second.disk?.stamp.identity
        var asked = 0
        app.confirmMixedEndingsSave = { _ in
            asked += 1
            self.app.recheckAllDocumentsForExternalChanges()
            XCTAssertEqual(second.disk?.stamp.identity, read, "the recheck waits for the save to end")
            return false
        }
        XCTAssertFalse(app.saveAs(first, to: a))
        XCTAssertEqual(asked, 1)
        XCTAssertNotNil(first.disk)
        XCTAssertNotEqual(first.disk?.stamp.identity, second.disk?.stamp.identity, "no two tabs record one file")
        XCTAssertEqual(try bytes(b), "template\n")
    }

    /// P2-08: a file opened while a Save As question is open waits until the save ends,
    /// so the save cannot write to a file that got its own tab meanwhile.
    func testAnOpenDuringASaveAsQuestionWaitsUntilTheSaveEnds() throws {
        let a = try file("held-a.txt", "a\r\nb\n")
        let c = try file("held-c.txt", "c text")
        let document = try open(a)
        let tabsAtC = { self.app.documents.filter { $0.file?.lastPathComponent == "held-c.txt" } }
        var asked = 0
        app.confirmMixedEndingsSave = { _ in
            asked += 1
            self.app.open(urls: [c])
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            XCTAssertEqual(tabsAtC().count, 0, "the open waits for the save to end")
            return true
        }
        XCTAssertTrue(app.saveAs(document, to: c))
        XCTAssertEqual(asked, 1)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(tabsAtC().map(\.id), [document.id])
        XCTAssertEqual(app.activeDocument?.id, document.id)
    }

    /// P2-09: an abandoned follow puts the earlier tab back only if its own question is
    /// what took the screen; a tab shown since then stays.
    func testAnAbandonedFollowDoesNotHideATabShownDuringTheQuestion() throws {
        let a = try file("shown-a.txt", "from A")
        let b = try file("shown-b.txt", "from B")
        let first = try open(a)
        _ = try open(b)
        let fourth = try open(file("shown-d.txt", "d"))
        _ = try open(file("shown-other.txt", "x"))
        try edit(first, to: "first's edit")
        let handle = try FileHandle(forWritingTo: a)
        try handle.write(contentsOf: Data("changed A".utf8))
        try handle.close()
        let c = folder.appendingPathComponent("shown-c.txt")
        XCTAssertEqual(rename(a.path, c.path), 0)
        app.askReload = { _, _ in
            XCTAssertEqual(rename(b.path, c.path), 0)
            self.app.activate(fourth)
            return false
        }
        app.open(urls: [c])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(first.file?.lastPathComponent, "shown-a.txt")
        XCTAssertEqual(app.activeDocument?.id, fourth.id)
    }

    /// P2-09: a folder moved away and linked back is not the document's file still being
    /// at its old name.
    func testOpeningAMovedFileFollowsItPastALinkedFolderAtTheOldName() throws {
        let old = folder.appendingPathComponent("old-dir")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: false)
        let a = old.appendingPathComponent("note.txt")
        try Data("text".utf8).write(to: a)
        let document = try open(a)
        _ = try open(file("dir-other.txt", "x"))
        let new = folder.appendingPathComponent("new-dir")
        try FileManager.default.moveItem(at: old, to: new)
        try FileManager.default.createSymbolicLink(at: old, withDestinationURL: new)
        app.open(urls: [new.appendingPathComponent("note.txt")])
        waitUntil { self.app.activeDocument?.id == document.id }
        XCTAssertEqual(document.file?.deletingLastPathComponent().lastPathComponent, "new-dir")
        XCTAssertEqual(document.url?.deletingLastPathComponent().lastPathComponent, "new-dir")
    }

    /// P2-09: a recheck does not bind the moved file's tab to a name another tab holds,
    /// reached through a symbolic link left at the old name.
    func testARecheckDoesNotBindATabToANameAnotherTabHolds() throws {
        let a = try file("recheck-a.txt", "from A")
        let b = try file("recheck-b.txt", "from B")
        let first = try open(a)
        let second = try open(b)
        let third = try open(file("recheck-other.txt", "x"))
        XCTAssertEqual(rename(a.path, b.path), 0)
        try FileManager.default.createSymbolicLink(at: a, withDestinationURL: b)
        app.askReload = { _, _ in false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(first.file?.lastPathComponent, "recheck-a.txt")
        XCTAssertEqual(second.file?.lastPathComponent, "recheck-b.txt")
        app.open(urls: [b])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(app.activeDocument?.id, third.id)
        XCTAssertEqual(second.url?.lastPathComponent, "recheck-b.txt")
        XCTAssertEqual(second.currentText, "from B")
    }

    /// P2-09: the tab that sits at the opened name comes before a tab whose old name
    /// has become a symbolic link to it.
    func testOpeningANameShowsItsOwnTabBeforeOneLinkedToIt() throws {
        let a = try file("alias-a.txt", "from A")
        let b = try file("alias-b.txt", "from B")
        let first = try open(a)
        let second = try open(b)
        _ = try open(file("alias-other.txt", "x"))
        try FileManager.default.removeItem(at: a)
        try FileManager.default.createSymbolicLink(at: a, withDestinationURL: b)
        try Data("replaced B".utf8).write(to: b, options: .atomic)
        app.askReload = { _, _ in false }
        app.open(urls: [b])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(app.activeDocument?.id, second.id)
        XCTAssertEqual(second.file?.lastPathComponent, "alias-b.txt")
        XCTAssertEqual(second.url?.lastPathComponent, "alias-b.txt")
        XCTAssertEqual(first.file?.lastPathComponent, "alias-a.txt")
        XCTAssertEqual(first.url?.lastPathComponent, "alias-a.txt")
    }

    /// P2-09: a moved file that cannot be followed is not shown under its old binding.
    func testOpeningAMovedFileThatCannotBeFollowedDoesNotShowTheOldTab() throws {
        let a = try file("big.txt", "abcdefgh")
        let document = try open(a)
        let other = try open(file("elsewhere-tab.txt", "x"))
        let b = folder.appendingPathComponent("big-moved.txt")
        try FileManager.default.moveItem(at: a, to: b)
        let limit = TextFileReader.sizeLimit
        TextFileReader.sizeLimit = 4
        defer { TextFileReader.sizeLimit = limit }
        let earlier = Set(app.toasts.map(\.id))
        app.open(urls: [b])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(app.activeDocument?.id, other.id)
        XCTAssertEqual(document.url?.lastPathComponent, "big.txt")
        XCTAssertEqual(document.file?.lastPathComponent, "big.txt")
        XCTAssertTrue(app.toasts.contains { !earlier.contains($0.id) && $0.text.contains("could not follow") },
                      "the user is told why nothing opened")
    }

    /// P2-09: a symbolic link left at the old name is not the document's file still being there.
    func testOpeningAMovedFileFollowsItPastASymlinkLeftAtTheOldName() throws {
        let a = try file("linked-old.txt", "text")
        let document = try open(a)
        _ = try open(file("linked-other.txt", "x"))
        let b = folder.appendingPathComponent("linked-new.txt")
        try FileManager.default.moveItem(at: a, to: b)
        try FileManager.default.createSymbolicLink(at: a, withDestinationURL: b)
        app.open(urls: [b])
        waitUntil { self.app.activeDocument?.id == document.id }
        XCTAssertEqual(document.url?.lastPathComponent, "linked-new.txt")
        try FileManager.default.removeItem(at: a)
        try edit(document, to: "edited")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(b), "edited")
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    }

    /// P2-08: a Save As onto the document's own moved file never reloads without asking,
    /// even a clean document with automatic reload on.
    func testSaveAsOntoItsOwnMovedFileAsksBeforeReloadingACleanDocument() throws {
        let a = try file("clean-old.txt", "old text")
        let document = try open(a)
        let b = folder.appendingPathComponent("clean-new.txt")
        try FileManager.default.moveItem(at: a, to: b)
        let handle = try FileHandle(forWritingTo: b)
        try handle.write(contentsOf: Data("new text".utf8))
        try handle.close()
        XCTAssertTrue(app.settings.autoReloadCleanDocuments)
        var asked = 0
        app.askReload = { _, _ in asked += 1; return false }
        XCTAssertTrue(app.saveAs(document, to: b))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(document.currentText, "old text")
        XCTAssertEqual(try bytes(b), "old text")
        XCTAssertEqual(document.url?.lastPathComponent, "clean-new.txt")
    }

    func testAFileSavedPastTheOpenLimitCanBeSavedAgain() throws {
        let url = try file("grown.txt", "abc")
        let document = try open(url)
        let limit = TextFileReader.sizeLimit
        TextFileReader.sizeLimit = 4
        defer { TextFileReader.sizeLimit = limit }
        try edit(document, to: "abcdefgh")
        XCTAssertTrue(app.save(document))
        try edit(document, to: "abcdefghi")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "abcdefghi")
    }

    // MARK: Quitting

    func testCancellingQuitKeepsTheEarlierDiscardedDocumentDirty() throws {
        let first = try open(file("first.txt", "1"))
        let second = try open(file("second.txt", "2"))
        try edit(first, to: "1 edited")
        try edit(second, to: "2 edited")
        app.askSaveBeforeClosing = { $0.id == first.id ? .dontSave : .cancel }
        XCTAssertEqual(app.handleTermination(), .terminateCancel)
        XCTAssertTrue(first.isDirty)
        XCTAssertTrue(second.isDirty)
    }

    // MARK: P2-02 mixed line endings

    private static let newerSessionFields = ["eolMixed", "target", "stamp", "disk"]

    /// Saves a session holding a dirty draft, optionally strips the new fields
    /// as an older version would have, changes the disk, and restores it.
    private func restoredDraft(named name: String, content: String = "a\r\nb\r\nc\nd\n", legacy: Bool,
                               whileClosed: (URL) throws -> Void = { _ in }) throws -> Document {
        let url = try file(name, content)
        let document = try open(url)
        try edit(document, to: "a\nb\nc\nd\nedited\n")
        app.saveSession()
        let sessionURL = AppState.supportDirectory.appendingPathComponent("session.json")
        var session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        var entries = try XCTUnwrap(session["docs"] as? [[String: Any]])
            .filter { ($0["path"] as? String)?.hasSuffix(name) == true }
        XCTAssertEqual(entries.count, 1)
        if legacy { Self.newerSessionFields.forEach { entries[0][$0] = nil } }
        session["docs"] = entries
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        document.isDirty = false
        app.requestClose(document)
        try whileClosed(url)
        app.restoreSession()
        return try XCTUnwrap(app.documents.last { $0.url?.path.hasSuffix(name) == true })
    }

    func testARestoredDraftOfAMixedFileStillAsks() throws {
        for legacy in [false, true] {
            let document = try restoredDraft(named: "draft-\(legacy).txt", legacy: legacy)
            XCTAssertTrue(document.isDirty)
            XCTAssertTrue(document.hasMixedLineEndings, "legacy: \(legacy)")
        }
    }

    func testADraftWhoseFileChangedWhileTheAppWasClosedAsksBeforeOverwriting() throws {
        let theirs = "x\r\ny\n"
        let document = try restoredDraft(named: "closed.txt", content: "a\nb\n", legacy: false) {
            try Data(theirs.utf8).write(to: $0)
        }
        var asked = 0, askedToConvert = 0
        app.askReload = { _, _ in asked += 1; return false }
        app.confirmMixedEndingsSave = { _ in askedToConvert += 1; return false }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(askedToConvert, 1)
        XCTAssertEqual(try bytes(try XCTUnwrap(document.url)), theirs)
    }

    func testAnOldDraftWithoutFileDetailsAsksBeforeOverwriting() throws {
        let document = try restoredDraft(named: "old-draft.txt", content: "a\n", legacy: true) {
            try Data("changed since".utf8).write(to: $0)
        }
        var asked = 0
        app.askReload = { _, _ in asked += 1; return true }
        _ = app.save(document)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(try XCTUnwrap(document.url)), "changed since")
    }

    /// An older draft must stay tied to the file it was a draft of.
    func testWhenADraftCannotBeWrittenTheOlderOneKeepsItsOwnFile() throws {
        let document = try open(file("A.txt", "a"))
        try edit(document, to: "draft of A")
        app.saveSession()
        XCTAssertTrue(app.saveAs(document, to: folder.appendingPathComponent("B.txt")))
        try edit(document, to: "newer edit of B")
        let drafts = AppState.supportDirectory.appendingPathComponent("Drafts").path
        XCTAssertEqual(chmod(drafts, 0o500), 0)
        defer { chmod(drafts, 0o700) }
        app.saveSession()
        let data = try Data(contentsOf: AppState.supportDirectory.appendingPathComponent("session.json"))
        let session = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entry = try XCTUnwrap((session["docs"] as? [[String: Any]])?.first { $0["id"] as? String == document.id.uuidString })
        XCTAssertNotNil(entry["draft"])
        XCTAssertEqual((entry["path"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }, "A.txt")
        XCTAssertEqual((entry["target"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }, "A.txt")
    }

    /// The index on disk must never point at a draft it was not written with.
    func testWhenTheSessionCannotBeSavedItsDraftIsLeftAsItWas() throws {
        let document = try open(file("A.txt", "a"))
        try edit(document, to: "draft of A")
        app.saveSession()
        XCTAssertTrue(app.saveAs(document, to: folder.appendingPathComponent("B.txt")))
        try edit(document, to: "newer edit of B")
        let support = AppState.supportDirectory
        XCTAssertEqual(chmod(support.path, 0o500), 0)
        app.saveSession()
        XCTAssertEqual(chmod(support.path, 0o700), 0)
        let data = try Data(contentsOf: support.appendingPathComponent("session.json"))
        let session = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entry = try XCTUnwrap((session["docs"] as? [[String: Any]])?.first { $0["id"] as? String == document.id.uuidString })
        XCTAssertEqual((entry["path"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }, "A.txt")
        let draft = support.appendingPathComponent("Drafts").appendingPathComponent(try XCTUnwrap(entry["draft"] as? String))
        XCTAssertEqual(try bytes(draft), "draft of A")

        app.saveSession()
        XCTAssertFalse(FileManager.default.fileExists(atPath: draft.path), "the replaced draft is cleaned up once it is safe")
    }

    func testADraftWhoseFolderComesBackCanStillBeSaved() throws {
        let away = folder.appendingPathComponent("away"), home = folder.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let document = try restoredDraft(named: "home/note.txt", content: "a\n", legacy: true) { _ in
            try FileManager.default.moveItem(at: home, to: away)
        }
        try FileManager.default.moveItem(at: away, to: home)
        app.askReload = { _, _ in false }
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(home.appendingPathComponent("note.txt")), "a\nb\nc\nd\nedited\n")
    }

    /// Older versions could store one file under two names.
    func testRestoringTwoNamesOfOneFileKeepsOneTabAndTheDraft() throws {
        let real = try file("real.txt", "text")
        let link = try link("alias.txt", to: "real.txt")
        let document = try open(real)
        try edit(document, to: "draft")
        app.saveSession()
        let sessionURL = AppState.supportDirectory.appendingPathComponent("session.json")
        var session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        let entry = try XCTUnwrap((session["docs"] as? [[String: Any]])?.first { ($0["path"] as? String)?.hasSuffix("real.txt") == true })
        var alias = entry
        alias["path"] = link.path
        alias["draft"] = nil
        alias["dirty"] = false
        alias["id"] = UUID().uuidString
        Self.newerSessionFields.forEach { alias[$0] = nil }
        session["docs"] = [alias, entry]
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        document.isDirty = false
        app.requestClose(document)
        app.restoreSession()
        XCTAssertEqual(openTabs, 1)
        XCTAssertEqual(app.documents.last?.currentText, "draft")
    }

    func testKeepingMineOverAFileThatBecameMixedAsksBeforeConverting() throws {
        let url = try file("notes.txt", "a\nb\n")
        let document = try open(url)
        try edit(document, to: "mine\n")
        try Data("a\r\nb\nc\n".utf8).write(to: url)
        app.askReload = { _, _ in false }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(document.currentText, "mine\n")
        XCTAssertTrue(document.hasMixedLineEndings)
    }

    func testDecliningTheMixedEndingsPromptLeavesTheFileUntouched() throws {
        let original = "a\r\nb\r\nc\nd\n"
        let url = try file("mixed.txt", original)
        let document = try open(url)
        XCTAssertTrue(document.hasMixedLineEndings)
        var asked = 0
        app.confirmMixedEndingsSave = { _ in asked += 1; return false }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try bytes(url), original)
    }

    func testAcceptingTheMixedEndingsPromptConvertsAndAsksOnlyOnce() throws {
        let url = try file("mixed.txt", "a\r\nb\r\nc\nd\n")
        let document = try open(url)
        var asked = 0
        app.confirmMixedEndingsSave = { _ in asked += 1; return true }
        XCTAssertTrue(app.save(document))
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "a\r\nb\r\nc\r\nd\r\n")
        XCTAssertEqual(asked, 1)
        XCTAssertFalse(document.hasMixedLineEndings)
    }

    func testChoosingAnEndingInTheMenuSettlesAMixedFileWithoutAPrompt() throws {
        let url = try file("mixed.txt", "a\r\nb\r\nc\nd\n")
        let document = try open(url)
        app.confirmMixedEndingsSave = { _ in XCTFail("should not ask"); return false }
        app.setLineEnding(.crlf)
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "a\r\nb\r\nc\r\nd\r\n")
    }

    func testUniformFilesNeverPrompt() throws {
        app.confirmMixedEndingsSave = { _ in XCTFail("should not ask"); return false }
        for (name, text) in [("lf.txt", "a\nb\n"), ("crlf.txt", "a\r\nb\r\n"), ("cr.txt", "a\rb\r"), ("none.txt", "a")] {
            let url = try file(name, text)
            let document = try open(url)
            XCTAssertFalse(document.hasMixedLineEndings, name)
            XCTAssertTrue(app.save(document), name)
            XCTAssertEqual(try bytes(url), text, name)
        }
    }

    // MARK: P2-03 find in selection

    private func scoped(_ text: String, _ selection: NSRange, find: String, replace: String) throws -> EditorController {
        let document = try open(try file("scope-\(UUID().uuidString).txt", text))
        let editor = try XCTUnwrap(document.controller)
        editor.textView.setSelectedRange(selection)
        app.setFindInSelection(true)
        app.findState.query = find
        app.findState.replacement = replace
        editor.textView.setSelectedRange(NSRange(location: selection.location, length: 0))
        return editor
    }

    func testRepeatedReplaceStaysInsideTheSelection() throws {
        let editor = try scoped("aaaa aaaa", NSRange(location: 0, length: 4), find: "a", replace: "")
        app.findNext()
        for _ in 0..<8 { app.replaceCurrent() }
        XCTAssertEqual(editor.text, " aaaa")
    }

    func testRepeatedReplaceWithLongerTextReachesTheWholeSelection() throws {
        let editor = try scoped("a a a a", NSRange(location: 0, length: 5), find: "a", replace: "long")
        app.findNext()
        for _ in 0..<3 { app.replaceCurrent() }
        XCTAssertEqual(editor.text, "long long long a")
    }

    func testKeepingMineKeepsTheSelectionRestriction() throws {
        let editor = try scoped("aa aa", NSRange(location: 0, length: 2), find: "a", replace: "b")
        let document = try XCTUnwrap(app.activeDocument)
        document.isDirty = true
        try Data("changed".utf8).write(to: try XCTUnwrap(document.url))
        app.askReload = { _, _ in false }
        app.recheckAllDocumentsForExternalChanges()
        app.replaceAll()
        XCTAssertEqual(editor.text, "bb aa")
    }

    func testAGroupedEditAroundTheSelectionStaysOutsideTheScope() throws {
        let editor = try scoped("LaaR", NSRange(location: 1, length: 2), find: "[a-z]", replace: "#")
        app.findState.options.useRegex = true
        defer { app.findState.options.useRegex = false }
        let storage = try XCTUnwrap(editor.textView.textStorage)
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 3, length: 0), with: "y")
        storage.replaceCharacters(in: NSRange(location: 1, length: 0), with: "x")
        storage.endEditing()
        XCTAssertEqual(editor.text, "LxaayR")
        app.replaceAll()
        XCTAssertTrue(editor.text.hasPrefix("Lx") && editor.text.hasSuffix("yR"), editor.text)
    }

    func testAReloadThatOnlyChangesLineEndingsAlsoEmptiesTheScope() throws {
        let editor = try scoped("aa\naa\n", NSRange(location: 0, length: 2), find: "a", replace: "b")
        let document = try XCTUnwrap(app.activeDocument)
        try Data("aa\r\naa\r\n".utf8).write(to: try XCTUnwrap(document.url))
        app.askReload = { _, _ in true }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(document.lineEnding, .crlf)
        app.replaceAll()
        XCTAssertEqual(editor.text, "aa\naa\n")
    }

    func testAnEmptyMatchAtTheEndOfTheDocumentIsReplacedThere() throws {
        let editor = try scoped("Labc", NSRange(location: 1, length: 3), find: "$", replace: "#")
        app.findState.options.useRegex = true
        defer { app.findState.options.useRegex = false }
        app.findNext()
        XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 4, length: 0))
        app.replaceCurrent()
        XCTAssertEqual(editor.text, "Labc#")
    }

    func testAnEmptiedScopeMatchesNothingEvenForAnEmptyRegex() throws {
        let editor = try scoped("one two three", NSRange(location: 4, length: 3), find: "x*", replace: "#")
        app.findState.options.useRegex = true
        defer { app.findState.options.useRegex = false }
        editor.setTextProgrammatic("completely different")
        app.replaceAll()
        XCTAssertEqual(editor.text, "completely different")
    }

    func testUndoAndReloadNeverWidenTheScope() throws {
        let editor = try scoped("aa aa", NSRange(location: 0, length: 2), find: "a", replace: "long")
        app.replaceAll()
        XCTAssertEqual(editor.text, "longlong aa")
        editor.textView.undoManager?.undo()
        XCTAssertEqual(editor.text, "aa aa")
        app.replaceAll()
        XCTAssertTrue(editor.text.hasSuffix(" aa"), editor.text)
        editor.setTextProgrammatic("aa aa aa")
        app.replaceAll()
        XCTAssertEqual(editor.text, "aa aa aa")
    }

    /// Scope is characters 10..<20 throughout.
    func testScopeAdjustmentAtEveryEdge() {
        let cases: [(name: String, edited: NSRange, delta: Int, expected: NSRange)] = [
            ("insert before", NSRange(location: 2, length: 3), 3, NSRange(location: 13, length: 10)),
            ("insert at start edge", NSRange(location: 10, length: 3), 3, NSRange(location: 13, length: 10)),
            ("insert inside", NSRange(location: 15, length: 3), 3, NSRange(location: 10, length: 13)),
            ("insert at end edge", NSRange(location: 20, length: 3), 3, NSRange(location: 10, length: 10)),
            ("edit after", NSRange(location: 25, length: 0), -2, NSRange(location: 10, length: 10)),
            ("replace first character", NSRange(location: 10, length: 4), 3, NSRange(location: 10, length: 13)),
            ("delete everything inside", NSRange(location: 10, length: 0), -10, NSRange(location: 10, length: 0)),
            ("replace 8..<12 with 1", NSRange(location: 8, length: 1), -3, NSRange(location: 9, length: 8)),
            ("replace 18..<22 with 1", NSRange(location: 18, length: 1), -3, NSRange(location: 10, length: 8)),
            ("replace 5..<25 with 4", NSRange(location: 5, length: 4), -16, NSRange(location: 9, length: 0)),
        ]
        for c in cases {
            XCTAssertEqual(SearchEngine.adjustScope(NSRange(location: 10, length: 10), editedRange: c.edited, delta: c.delta, isExact: true),
                           c.expected, c.name)
        }
    }

    func testTypingBeforeTheSelectionMovesTheScopeWithItsText() throws {
        let editor = try scoped("x aa aa", NSRange(location: 2, length: 2), find: "a", replace: "b")
        editor.replaceRangeUndoable(NSRange(location: 0, length: 0), with: "123")
        app.replaceAll()
        XCTAssertEqual(editor.text, "123x bb aa")
    }
}
