import Foundation
func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined(separator: " ") }
// 1. UTF-8 BOM file with one invalid byte (a Latin-1 e-acute)
let bom = Data([0xEF, 0xBB, 0xBF]) + Data("caf".utf8) + Data([0xE9]) + Data(" ok".utf8)
let d1 = FileEncoding.decode(bom)
let back = d1.encoding.encodeExact(d1.text)!
print("1. BOM+invalid: encoding=\(d1.encoding) hadDecodingErrors=\(d1.hadDecodingErrors)")
print("   original bytes:", hex(bom)); print("   bytes on resave:", hex(back), "| identical:", back == bom)
// control: UTF-16 BOM with odd body takes the byte-preserving Latin-1 path
let u16 = Data([0xFF, 0xFE, 0x61, 0x00, 0x62])
let dc = FileEncoding.decode(u16)
print("   control (UTF-16 BOM, odd body): encoding=\(dc.encoding) resave identical:", dc.encoding.encodeExact(dc.text) == u16)
// 2. mixed line endings, no edits
let mixed = "a\r\nb\r\nc\nd\n"
let eol = LineEnding.detect(in: mixed, default: .lf)
let resaved = eol.serialize(LineEnding.normalizeToLF(mixed))
print("2. mixed EOL: detected=\(eol) resave identical:", resaved == mixed, "| original:", hex(Data(mixed.utf8)), "| resaved:", hex(Data(resaved.utf8)))
// 3. all-NUL file
let zeros = Data(count: 4096)
let d3 = FileEncoding.decode(zeros)
print("3. 4096 NUL bytes: encoding=\(d3.encoding) looksBinary=\(d3.looksBinary) hadDecodingErrors=\(d3.hadDecodingErrors)")
// 4. UTF-8 text truncated mid-character
var trunc = Data("naïve café ☕".utf8); trunc.removeLast()
let d4 = FileEncoding.decode(trunc)
print("4. truncated UTF-8: encoding=\(d4.encoding) hadDecodingErrors=\(d4.hadDecodingErrors) text=\(d4.text)")
