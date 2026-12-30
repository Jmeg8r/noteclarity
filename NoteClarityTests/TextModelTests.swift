import XCTest
@testable import NoteClarity

/// Table-driven coverage of the exact-encoding contract (P1-04): decode
/// diagnostics, byte-preserving fallbacks, binary detection, and
/// exact-or-nil encoding with byte round-trips.
final class TextModelTests: XCTestCase {

    // MARK: Decode — clean paths

    func testStrictUTF8Decodes() {
        let decoded = FileEncoding.decode(Data("héllo\n".utf8))
        XCTAssertEqual(decoded.text, "héllo\n")
        XCTAssertEqual(decoded.encoding, .utf8)
        XCTAssertFalse(decoded.hadDecodingErrors)
        XCTAssertFalse(decoded.looksBinary)
    }

    func testUTF8BOMDecodes() {
        let decoded = FileEncoding.decode(Data([0xEF, 0xBB, 0xBF]) + Data("hi".utf8))
        XCTAssertEqual(decoded.text, "hi")
        XCTAssertEqual(decoded.encoding, .utf8bom)
        XCTAssertFalse(decoded.hadDecodingErrors)
    }

    func testUTF16BOMsDecode() {
        let le = FileEncoding.decode(Data([0xFF, 0xFE]) + "hi".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(le.text, "hi")
        XCTAssertEqual(le.encoding, .utf16le)
        let be = FileEncoding.decode(Data([0xFE, 0xFF]) + "hi".data(using: .utf16BigEndian)!)
        XCTAssertEqual(be.text, "hi")
        XCTAssertEqual(be.encoding, .utf16be)
    }

    func testBOMlessUTF16ASCIIDetected() {
        // ASCII UTF-16 is byte-valid UTF-8 (every other byte NUL); the parity
        // heuristic must win or the file opens as NUL-riddled UTF-8 and the
        // next save silently converts it.
        let le = FileEncoding.decode("hello".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(le.text, "hello")
        XCTAssertEqual(le.encoding, .utf16leNoBOM)
        XCTAssertFalse(le.looksBinary)
        let be = FileEncoding.decode("hello".data(using: .utf16BigEndian)!)
        XCTAssertEqual(be.text, "hello")
        XCTAssertEqual(be.encoding, .utf16beNoBOM)
    }

    func testSerializeExpandsEveryBareLFAndLeavesAnExistingCRLFAlone() {
        func units(_ text: String) -> [UInt16] { Array(text.utf16) }
        // A bare LF becomes the terminator, also straight before a combining mark.
        XCTAssertEqual(units(LineEnding.crlf.serialize("a\nb")), [97, 13, 10, 98])
        XCTAssertEqual(units(LineEnding.crlf.serialize("x\n\u{301}y")), [120, 13, 10, 769, 121])
        XCTAssertEqual(units(LineEnding.cr.serialize("x\n\u{301}y")), [120, 13, 769, 121])
        // A CRLF already in the text is one line ending: one terminator, never a doubled CR.
        XCTAssertEqual(units(LineEnding.crlf.serialize("x\r\n\u{301}y")), [120, 13, 10, 769, 121])
        XCTAssertEqual(units(LineEnding.cr.serialize("x\r\n\u{301}y")), [120, 13, 769, 121])
        XCTAssertEqual(units(LineEnding.crlf.serialize("a\r\nb")), [97, 13, 10, 98])
        XCTAssertEqual(units(LineEnding.cr.serialize("a\r\nb\nc")), [97, 13, 98, 13, 99])
        // A lone CR is copied, at the end too; LF output changes nothing.
        XCTAssertEqual(units(LineEnding.crlf.serialize("a\rb\r")), [97, 13, 98, 13])
        XCTAssertEqual(units(LineEnding.lf.serialize("a\r\nb\nc")), units("a\r\nb\nc"))
    }

    func testNormalizeToLFSeesALineEndingBeforeACombiningMark() {
        XCTAssertEqual(Array(LineEnding.normalizeToLF("x\r\n\u{301}y").utf16), [120, 10, 769, 121])
        XCTAssertEqual(Array(LineEnding.normalizeToLF("x\r\u{301}y").utf16), [120, 10, 769, 121])
    }

    func testNewFileEncodingsAreTheFiveExistingOnes() {
        XCTAssertEqual(FileEncoding.forNewFiles.map(\.rawValue), ["utf8", "utf8bom", "utf16le", "utf16be", "latin1"])
        XCTAssertEqual(Set(FileEncoding.allCases).subtracting(FileEncoding.forNewFiles), [.utf16leNoBOM, .utf16beNoBOM])
    }

    func testBOMlessUTF16NonASCIIDetected() {
        let decoded = FileEncoding.decode("héllo wörld".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(decoded.text, "héllo wörld")
        XCTAssertEqual(decoded.encoding, .utf16leNoBOM)
    }

    func testLatin1Fallback() {
        let decoded = FileEncoding.decode(Data([0x63, 0x61, 0x66, 0xE9]))   // "café" in Latin-1
        XCTAssertEqual(decoded.text, "café")
        XCTAssertEqual(decoded.encoding, .latin1)
        XCTAssertFalse(decoded.hadDecodingErrors)
    }

    func testEmptyData() {
        let decoded = FileEncoding.decode(Data())
        XCTAssertEqual(decoded.text, "")
        XCTAssertEqual(decoded.encoding, .utf8)
        XCTAssertFalse(decoded.hadDecodingErrors)
        XCTAssertFalse(decoded.looksBinary)
    }

    // MARK: Decode — diagnostics

    func testMalformedUTF8BOMBodyIsFlagged() {
        let decoded = FileEncoding.decode(Data([0xEF, 0xBB, 0xBF, 0xFF]))
        XCTAssertEqual(decoded.encoding, .latin1)
        XCTAssertTrue(decoded.hadDecodingErrors)
        XCTAssertFalse(decoded.text.isEmpty, "recovery must never yield an empty string")
    }

    func testBrokenUTF16BOMFallsBackBytePreserving() {
        let original = Data([0xFF, 0xFE, 0x41])   // LE BOM + odd-length body
        let decoded = FileEncoding.decode(original)
        XCTAssertTrue(decoded.hadDecodingErrors)
        XCTAssertEqual(decoded.encoding, .latin1)
        // Latin-1 is a bijective byte map: an untouched buffer must round-trip
        // the original bytes exactly.
        XCTAssertEqual(decoded.encoding.encodeExact(decoded.text), original)
    }

    func testBinaryDetectionOnNULFreeControlDensity() {
        let decoded = FileEncoding.decode(Data(repeating: 0x01, count: 100))
        XCTAssertTrue(decoded.looksBinary)
    }

    func testBinaryDetectionOnPNGHeader() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
        let decoded = FileEncoding.decode(png)
        XCTAssertTrue(decoded.looksBinary)
    }

    func testANSILogIsNotBinary() {
        let ansi = "\u{1B}[31mred\u{1B}[0m plain text with\ttabs\n"
        XCTAssertFalse(FileEncoding.looksBinary(Data(ansi.utf8)))
    }

    // MARK: Encode — exact or nil

    func testEncodeExactLatin1RejectsUnmappable() {
        XCTAssertNotNil(FileEncoding.latin1.encodeExact("héllo"))
        XCTAssertNil(FileEncoding.latin1.encodeExact("hi 🙂"))
    }

    func testEncodeLossyLatin1AlwaysProduces() {
        XCTAssertNotNil(FileEncoding.latin1.encodeLossy("hi 🙂"))
    }

    func testRoundTripsPreserveTextAndEncoding() {
        // (encoding, text chosen so detection re-identifies the encoding)
        let cases: [(FileEncoding, String)] = [
            (.utf8, "plain ascii\n"),
            (.utf8, "unicode 🙂 text\n"),
            (.utf8bom, "with bom\n"),
            (.utf16le, "sixteen le\n"),
            (.utf16be, "sixteen be\n"),
            (.latin1, "café au lait\n"),
        ]
        for (encoding, text) in cases {
            guard let data = encoding.encodeExact(text) else {
                XCTFail("\(encoding) failed to encode \(text)"); continue
            }
            let decoded = FileEncoding.decode(data)
            XCTAssertEqual(decoded.text, text, "\(encoding) round-trip text")
            XCTAssertEqual(decoded.encoding, encoding, "\(encoding) round-trip detection")
            XCTAssertFalse(decoded.hadDecodingErrors)
        }
    }

    func testUTF16EncodesCarryBOM() {
        XCTAssertEqual(Array(FileEncoding.utf16le.encodeExact("A")!.prefix(2)), [0xFF, 0xFE])
        XCTAssertEqual(Array(FileEncoding.utf16be.encodeExact("A")!.prefix(2)), [0xFE, 0xFF])
        XCTAssertEqual(Array(FileEncoding.utf8bom.encodeExact("A")!.prefix(3)), [0xEF, 0xBB, 0xBF])
    }

    // MARK: Line endings

    func testEOLDetection() {
        XCTAssertEqual(LineEnding.detect(in: "a\r\nb\r\n", default: .lf), .crlf)
        XCTAssertEqual(LineEnding.detect(in: "a\nb", default: .crlf), .lf)
        XCTAssertEqual(LineEnding.detect(in: "a\rb", default: .lf), .cr)
        XCTAssertEqual(LineEnding.detect(in: "a\r\nb\nc\n", default: .crlf), .lf)   // majority
        XCTAssertEqual(LineEnding.detect(in: "no endings", default: .crlf), .crlf)  // default
    }

    func testEOLNormalizeAndSerialize() {
        XCTAssertEqual(LineEnding.normalizeToLF("a\r\nb\rc\nd"), "a\nb\nc\nd")
        XCTAssertEqual(LineEnding.crlf.serialize("a\nb"), "a\r\nb")
        XCTAssertEqual(LineEnding.cr.serialize("a\nb"), "a\rb")
        XCTAssertEqual(LineEnding.lf.serialize("a\nb"), "a\nb")
    }

    func testEOLRoundTrip() {
        for eol in LineEnding.allCases {
            let buffer = "one\ntwo\nthree"
            XCTAssertEqual(LineEnding.normalizeToLF(eol.serialize(buffer)), buffer, "\(eol)")
        }
    }

    // MARK: SemVer

    func testSemVerParsing() {
        XCTAssertEqual(SemVer.parse("v2.1.0"), [2, 1, 0])
        XCTAssertEqual(SemVer.parse("2.1"), [2, 1, 0])
        XCTAssertEqual(SemVer.parse("2.1.0-beta+5"), [2, 1, 0])
        XCTAssertNil(SemVer.parse("garbage"))
        XCTAssertNil(SemVer.parse(""))
        for invalid in ["1..2", "1.x.3", "1.2.3.4", "1.2.", "-1", "1.9999999999999999999999999"] {
            XCTAssertNil(SemVer.parse(invalid), invalid)
        }
    }

    func testSemVerComparison() {
        XCTAssertTrue(SemVer.isNewer("2.0.1", than: "2.0.0"))
        XCTAssertTrue(SemVer.isNewer("v3", than: "2.9.9"))
        XCTAssertFalse(SemVer.isNewer("2.0.0", than: "2.0.0"))
        XCTAssertFalse(SemVer.isNewer("1.9.9", than: "2.0.0"))
        XCTAssertFalse(SemVer.isNewer("garbage", than: "1.0"))
    }

    // MARK: Word completion + line index

    func testWordCompletionMatching() {
        let cache = ["prefix", "PREface", "pre", "xpre"]
        XCTAssertEqual(WordCompletion.matches(for: "pre", in: cache), ["prefix", "PREface"])
        XCTAssertEqual(WordCompletion.matches(for: "", in: cache), [])
    }

    func testLineIndexLookup() {
        let starts = [0, 4, 8, 12]
        XCTAssertEqual(LineIndex.of(0, in: starts), 0)
        XCTAssertEqual(LineIndex.of(3, in: starts), 0)
        XCTAssertEqual(LineIndex.of(4, in: starts), 1)
        XCTAssertEqual(LineIndex.of(11, in: starts), 2)
        XCTAssertEqual(LineIndex.of(100, in: starts), 3)
    }

    func testPositionsFollowTheirTextWhenLineEndingsAreConverted() {
        // a CR LF U+0301 b CR c LF f: line starts on LF alone are [0, 3, 8].
        let text = "a\r\n\u{0301}b\rc\nf"
        XCTAssertEqual(Array(LineEnding.normalizeToLF(text).utf16), Array("a\n\u{0301}b\nc\nf".utf16))
        XCTAssertEqual([0, 1, 2, 3, 5, 6, 8, 9, 99].map { LineEnding.offsetAfterNormalizing($0, in: text) },
                       [0, 1, 1, 2, 4, 5, 7, 8, 8])
        XCTAssertEqual(LineEnding.offsetAfterNormalizing(-4, in: text), 0)
        XCTAssertEqual(LineEnding.offsetAfterNormalizing(Int.max, in: text), 8)
        XCTAssertEqual(LineEnding.lineNumbersAfterNormalizing(text), [0, 1, 3])
        XCTAssertEqual(LineEnding.lineNumbersAfterNormalizing("x\ny\nz"), [0, 1, 2])
        XCTAssertEqual(LineEnding.lineNumbersAfterNormalizing("x\ry"), [0], "a lone CR adds no line counted on LF")
        XCTAssertEqual(LineEnding.lineNumbersAfterNormalizing("\r\r\nq\r"), [0, 2])
        XCTAssertEqual(LineEnding.lineNumbersAfterNormalizing(""), [0])
        XCTAssertEqual(LineEnding.offsetAfterNormalizing(3, in: "x\ny\nz"), 3)
    }

    func testTextForSaveConvertsOnlyWhenTheFileReadsBackAsTheSameText() {
        func saved(_ ending: LineEnding, _ buffer: String, _ encode: @escaping (String) -> Data?) -> [UInt16] {
            Array(ending.textForSave(buffer, encode: encode).utf16)
        }
        let utf8: (String) -> Data? = { FileEncoding.utf8.encodeExact($0) }
        XCTAssertEqual(saved(.lf, "a\r\nb\rc\r\r\nd", utf8), Array("a\nb\nc\n\nd".utf16))
        XCTAssertEqual(saved(.crlf, "a\r\nb\rc\nd", utf8), Array("a\r\nb\r\nc\r\nd".utf16))
        XCTAssertEqual(saved(.cr, "a\r\nb\rc\nd", utf8), Array("a\rb\rc\rd".utf16))
        XCTAssertEqual(saved(.crlf, "a\nb", utf8), Array("a\r\nb".utf16))
        XCTAssertEqual(saved(.lf, "a\r\n\u{4F60}\r", { FileEncoding.utf16le.encodeExact($0) }), Array("a\n\u{4F60}\n".utf16))

        // Converted, the bytes are detected as UTF-16; as they are, as UTF-8.
        let nul = "A\r\nB\u{0000}"
        XCTAssertEqual(FileEncoding.decode(Data(nul.utf8)).encoding, .utf8)
        XCTAssertNotEqual(FileEncoding.decode(Data("A\nB\u{0000}".utf8)).encoding, .utf8)
        XCTAssertEqual(saved(.lf, nul, utf8), Array(nul.utf16))
        // The same with a character Latin-1 cannot hold, once UTF-8 is chosen for the save.
        let euro = "\u{20AC}\r\nA\u{0000}"
        XCTAssertNil(FileEncoding.latin1.encodeExact(euro))
        XCTAssertEqual(saved(.lf, euro, { FileEncoding.latin1.encodeExact($0) }), Array("\u{20AC}\nA\u{0000}".utf16),
                       "nothing to compare while the text cannot be encoded")
        XCTAssertEqual(saved(.lf, euro, utf8), Array(euro.utf16))
        XCTAssertEqual(saved(.lf, euro, { FileEncoding.latin1.encodeLossy($0) }), Array(euro.utf16))

        // Both forms are detected as the same encoding, UTF-16, but read back as other text.
        let spread = "A\u{0000}\r\u{0000}B\u{0000}\r\u{0000}C\u{0000}"
        let asItIs = LineEnding.crlf.serialize(spread)
        let converted = LineEnding.crlf.serialize(LineEnding.normalizeToLF(spread))
        XCTAssertEqual(FileEncoding.decode(Data(asItIs.utf8)).encoding, FileEncoding.decode(Data(converted.utf8)).encoding)
        XCTAssertEqual(saved(.crlf, spread, utf8), Array(asItIs.utf16))

        // No NUL in the text: a BOM-less UTF-16 file too short to be recognised once converted.
        XCTAssertEqual(saved(.lf, "\r\n", { FileEncoding.utf16leNoBOM.encodeExact($0) }), Array("\r\n".utf16))

        // A NUL alone is not the exception: in a longer text one NUL is too few for the
        // UTF-16 detection either way, and the text is converted.
        let alike = "Hello\r\nworld\u{0000}"
        XCTAssertEqual(FileEncoding.decode(Data(alike.utf8)).encoding, .utf8)
        XCTAssertEqual(saved(.lf, alike, utf8), Array("Hello\nworld\u{0000}".utf16))
    }

}
