import Foundation
import CryptoKit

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

    var message: Data {
        Data("Mejournal update v1\n\(version)\n\(build)\n\(size)\n\(sha256)\n".utf8)
    }

    var download: URL {
        URL(string: "https://github.com/taekchef/Mejournal/releases/download/v\(version)/Mejournal-macOS.zip")!
    }

    static func read(_ data: Data) throws -> Self {
        let manifest = try JSONDecoder().decode(Self.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: publicKey)!)
        guard let signature = Data(base64Encoded: manifest.signature),
              key.isValidSignature(signature, for: manifest.message),
              components(manifest.version) != nil, manifest.size > 0, manifest.build > 0
        else { throw UpdateError.invalid }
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
        case .invalid: return "更新校验未通过，已停止安装。请稍后重试。"
        case .offline: return "暂时无法取得更新，请检查网络后重试。"
        case .location: return "无法替换当前位置的应用。请将 Mejournal 移到可写的「应用程序」文件夹，或从官网手动更新。"
        case .restart: return "新版未能打开，已恢复原版本。"
        case .recovery(let url): return "无法重新打开应用。原版本保留在 \(url.path)，请从官网重新安装。"
        }
    }
}
