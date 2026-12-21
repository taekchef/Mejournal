import Foundation
import CryptoKit

struct ReleaseSection: Codable {
    let title: String
    let items: [String]

    var text: String { ([title] + items.map { "• " + $0 }).joined(separator: "\n") }
}

/// The signing key belongs to the publisher. The app only contains its public half.
struct UpdateManifest: Codable {
    static let publicKey = "QEbHS0kGjhXw3MWTQWgC/LAum6H3MWbTS8qNF4uTuTA="
    static let identifier = "com.changfenhuang.mejournal"
    static let feed = URL(string: "https://taekchef.github.io/Mejournal/update.json")!

    let version: String
    let build: Int
    let size: Int
    let sha256: String
    var signature = ""
    var notes: [String: [ReleaseSection]]?
    var notesSignature: String?

    var message: Data {
        Data("Mejournal update v1\n\(version)\n\(build)\n\(size)\n\(sha256)\n".utf8)
    }

    // Keep the archive signature readable by installed clients. Bind the notes
    // to this exact release separately, including every language in the cache.
    func notesMessage() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try message + encoder.encode(notes)
    }

    func sections(for language: String = LocalizedDate.language) -> [ReleaseSection] {
        (notes?[language] ?? notes?["en"] ?? []).filter { !$0.items.isEmpty }
    }

    var releaseNotes: String? {
        let text = sections().map(\.text).joined(separator: "\n\n")
        return text.isEmpty ? nil : text
    }

    var download: URL {
        URL(string: "https://github.com/taekchef/Mejournal/releases/download/v\(version)/Mejournal-macOS.zip")!
    }

    static func read(_ data: Data) throws -> Self {
        var manifest = try JSONDecoder().decode(Self.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: publicKey)!)
        guard let signature = Data(base64Encoded: manifest.signature),
              key.isValidSignature(signature, for: manifest.message),
              components(manifest.version) != nil, manifest.size > 0, manifest.build > 0
        else { throw UpdateError.invalid }
        if manifest.notes != nil {
            guard let signature = Data(base64Encoded: manifest.notesSignature ?? ""),
                  key.isValidSignature(signature, for: try manifest.notesMessage()) else {
                // Untrusted text must never be shown, even after a restart.
                manifest.notes = nil
                manifest.notesSignature = nil
                return manifest
            }
        }
        return manifest
    }

    private static func components(_ version: String) -> [Int]? {
        let values = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = values.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == version else { return nil }
        return numbers
    }

    func isNewer(than version: String, build: Int) -> Bool {
        guard self.build > build, let current = Self.components(version), let next = Self.components(self.version)
        else { return false }
        return !next.lexicographicallyPrecedes(current)
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func verify(_ archive: Data) throws {
        guard archive.count == size, Self.digest(archive) == sha256 else { throw UpdateError.invalid }
    }

    static func appInfo(_ data: Data) throws -> (version: String, build: Int) {
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == identifier,
              info["CFBundleExecutable"] as? String == "Mejournal",
              let version = info["CFBundleShortVersionString"] as? String, components(version) != nil,
              let number = info["CFBundleVersion"] as? String, let build = Int(number), build > 0
        else { throw UpdateError.invalid }
        return (version, build)
    }
}

enum UpdateError: LocalizedError {
    case invalid, offline, location, restart, recovery(URL)

    var errorDescription: String? {
        switch self {
        case .invalid: return tr("invalidUpdate")
        case .offline: return tr("offline")
        case .location: return tr("location")
        case .restart: return tr("restartFailed")
        case .recovery(let url): return tr("recovery", url.path)
        }
    }
}
