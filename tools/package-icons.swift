import Foundation
import CryptoKit

// A build-scoped key ties the offline archive to exactly this compilation.
// Only the public key is in the apps. The release feed still uses its own key.
let key = Curve25519.Signing.PrivateKey()
let files = FileManager.default
let build = URL(fileURLWithPath: "build", isDirectory: true)
let base = build.appendingPathComponent("Mejournal.app")
let work = build.appendingPathComponent("icons")
let primary = CommandLine.arguments[1]
let set = work.appendingPathComponent("variants")
try files.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? files.removeItem(at: set) }

func run(_ tool: String, _ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = arguments
    task.environment = ProcessInfo.processInfo.environment.merging(["COPYFILE_DISABLE":"1"]) { _, new in new }
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
}

func configure(_ app: URL, _ icon: String) throws {
    let source = work.appendingPathComponent(icon)
    let plist = app.appendingPathComponent("Contents/Info.plist")
    var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as! [String: Any]
    let metadata = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: source.appendingPathComponent("Info.plist")))
    for name in ["CFBundleIconFile", "CFBundleIconName"] {
        guard let value = metadata[name], value == icon else { throw CocoaError(.fileReadCorruptFile) }
        info[name] = value
    }
    info["MejournalIconKey"] = key.publicKey.rawRepresentation.base64EncodedString()
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    for file in ["Assets.car", icon + ".icns"] {
        try files.copyItem(at: source.appendingPathComponent(file),
                           to: app.appendingPathComponent("Contents/Resources").appendingPathComponent(file))
    }
}

let icons = try files.contentsOfDirectory(atPath: base.appendingPathComponent("Contents/Resources/AppIcons").path)
    .filter { $0.hasSuffix(".icns") }.map { String($0.dropLast(5)) }.sorted()
for icon in icons {
    let directory = set.appendingPathComponent(icon)
    let variant = directory.appendingPathComponent("Mejournal.app")
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    try files.copyItem(at: base, to: variant)
    try configure(variant, icon)
    try run("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", variant.path])
    try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", variant.path])
}
let archive = work.appendingPathComponent("icons.tar.xz")
try run("/usr/bin/tar", ["-cJf", archive.path, "-C", set.path] + icons)
let body = try Data(contentsOf: archive)
let pack = try key.signature(for: body) + body
try configure(base, primary)
try pack.write(to: base.appendingPathComponent("Contents/Resources/Mejournal-Icons.pack"), options: .atomic)
try pack.write(to: build.appendingPathComponent("Mejournal-Icons.pack"), options: .atomic)
