import Foundation
import CryptoKit

/// Developer tool only. Never ship or commit the private key.
@main
enum SignUpdate {
    static func main() {
        do { try run() } catch {
            FileHandle.standardError.write(Data("Unable to sign this update: \(error)\n".utf8))
            exit(1)
        }
    }

    static func run() throws {
        let manager = FileManager.default
        let folder = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: false)
            .appendingPathComponent("Mejournal Release", isDirectory: true)
        let keyFile = folder.appendingPathComponent("update.ed25519")
        let args = CommandLine.arguments
        if args.count == 2, args[1] == "--initialize" {
            // Only for the very first release. A replacement key cannot update past installations.
            umask(0o077)
            try manager.createDirectory(at: folder, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
            let key = Curve25519.Signing.PrivateKey()
            try key.rawRepresentation.write(to: keyFile, options: .withoutOverwriting)
            print(key.publicKey.rawRepresentation.base64EncodedString())
            return
        }
        guard args.count == 3 else { throw UpdateError.invalid }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyFile))
        guard key.publicKey.rawRepresentation.base64EncodedString() == UpdateManifest.publicKey
        else { throw UpdateError.invalid }
        let app = try UpdateManifest.appInfo(Data(contentsOf: URL(fileURLWithPath: args[2])))
        let archive = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        var manifest = UpdateManifest(version: app.version, build: app.build, size: archive.count,
                                      sha256: UpdateManifest.digest(archive))
        manifest.signature = try key.signature(for: manifest.message).base64EncodedString()
        let file = URL(fileURLWithPath: "tools/release-notes/\(app.version).json")
        let notes = try JSONDecoder().decode([String: [ReleaseSection]].self, from: Data(contentsOf: file))
        func hasText(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard notes["en"] != nil, notes.values.allSatisfy({ groups in
            !groups.isEmpty && groups.allSatisfy { hasText($0.title) && !$0.items.isEmpty && $0.items.allSatisfy(hasText) }
        }) else { throw UpdateError.invalid }
        manifest.notes = notes
        manifest.notesSignature = try key.signature(for: manifest.notesMessage()).base64EncodedString()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(manifest) + Data([0x0a])
        let checked = try UpdateManifest.read(data)
        try checked.verify(archive)
        guard checked.notes != nil else { throw UpdateError.invalid }
        try data.write(to: URL(fileURLWithPath: "docs/update.json"), options: .atomic)
        print("Signed Mejournal \(app.version) (\(app.build)) — \(manifest.size) bytes")
    }
}
