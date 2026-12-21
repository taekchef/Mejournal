import Foundation
import CryptoKit

/// The distributed app carries the signed, complete variants. The installed
/// variants share one archive outside the bundle, so it never contains itself.
struct NativeIcons {
    static let filename = "Mejournal-Icons.pack"
    let version: String
    let build: Int
    let primary: AppIcon
    let publicKey: Data
    private let bundled: URL
    private let cache: URL

    init(app: URL, info: Data) throws {
        let identity = try UpdateManifest.appInfo(info)
        guard let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
              let name = plist["CFBundleIconName"] as? String, let icon = AppIcon(rawValue: name),
              let encoded = plist["MejournalIconKey"] as? String, let key = Data(base64Encoded: encoded)
        else { throw UpdateError.invalid }
        version = identity.version
        build = identity.build
        primary = icon
        publicKey = key
        bundled = app.appendingPathComponent("Contents/Resources").appendingPathComponent(Self.filename)
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: false)
        cache = support.appendingPathComponent("Mejournal Icons").appendingPathComponent(Self.filename)
    }

    private func verify(_ data: Data) throws {
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard data.count > 64, key.isValidSignature(data.prefix(64), for: data.dropFirst(64))
        else { throw UpdateError.invalid }
    }

    /// Only an explicit switch may recover a missing local archive. The same
    /// build's public key is pinned in the signed application, not in the cache.
    func load() async throws -> Data {
        if FileManager.default.fileExists(atPath: bundled.path) { return try embedded() }
        if let data = try? Data(contentsOf: cache), (try? verify(data)) != nil { return data }
        let link = URL(string: "https://github.com/taekchef/Mejournal/releases/download/v\(version)/\(Self.filename)")!
        let file = try await UpdateNetwork.fetch(link)
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file)
        try verify(data)
        return data
    }

    func embedded() throws -> Data {
        let data = try Data(contentsOf: bundled)
        try verify(data)
        return data
    }

    func cacheForNextLaunch(_ data: Data) throws {
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: cache, options: .atomic)
    }
}
