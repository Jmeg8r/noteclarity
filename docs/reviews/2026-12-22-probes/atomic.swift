import Foundation
let fm = FileManager.default
// Works in a new folder of its own, so nothing that already exists is touched.
let dir = fm.temporaryDirectory.appendingPathComponent("nc-atomic-probe-\(UUID().uuidString)")
try! fm.createDirectory(at: dir, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: dir) }
func kind(_ u: URL) -> String { (try? fm.attributesOfItem(atPath: u.path)[.type] as? FileAttributeType)?.rawValue ?? "?" }
// 1. symlink
let real = dir.appendingPathComponent("real.txt"), link = dir.appendingPathComponent("link.txt")
try! "old".write(to: real, atomically: false, encoding: .utf8)
try! fm.createSymbolicLink(at: link, withDestinationURL: real)
print("before: link is", kind(link))
try! Data("new".utf8).write(to: link, options: .atomic)
print("after save via symlink path: link is", kind(link), "| real.txt =", try! String(contentsOf: real), "| link.txt =", try! String(contentsOf: link))
// 2. hard link
let a = dir.appendingPathComponent("a.txt"), b = dir.appendingPathComponent("b.txt")
try! "old".write(to: a, atomically: false, encoding: .utf8)
try! fm.linkItem(at: a, to: b)
try! Data("new".utf8).write(to: a, options: .atomic)
print("after save of a.txt (hard-linked to b.txt): a =", try! String(contentsOf: a), "| b =", try! String(contentsOf: b))
// 3. permissions + xattr
let p = dir.appendingPathComponent("p.sh")
try! "old".write(to: p, atomically: false, encoding: .utf8)
try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.path)
let name = "com.apple.metadata:_kMDItemUserTags"
let val = Data("probe".utf8)
// Checked: a failed setup would look like the write losing the attribute.
let wasSet = val.withUnsafeBytes { setxattr(p.path, name, $0.baseAddress, val.count, 0, 0) } == 0
precondition(wasSet && getxattr(p.path, name, nil, 0, 0, 0) >= 0, "could not set the extended attribute before the write")
try! Data("new".utf8).write(to: p, options: .atomic)
let perms = (try! fm.attributesOfItem(atPath: p.path)[.posixPermissions] as! NSNumber).intValue
print("after save: perms =", String(perms, radix: 8), "| xattr present =", getxattr(p.path, name, nil, 0, 0, 0) >= 0)
