import AppKit

/// Anonymous reads only. Only the signed version number determines the release URL.
final class UpdateNetwork: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: UpdateNetwork(), delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let hosts = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
        let allowed = task.originalRequest?.url?.host == "github.com" && request.url?.scheme == "https"
            && hosts.contains(request.url?.host ?? "")
        completionHandler(allowed ? request : nil)
    }

    static func fetch(_ url: URL) async throws -> URL {
        let (file, response) = try await session.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw UpdateError.offline
        }
        return file
    }
}

extension UpdateManifest {
    static func latest() async throws -> Self {
        let file = try await UpdateNetwork.fetch(feed)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let update = try? read(Data(contentsOf: file, options: .mappedIfSafe)) else { throw UpdateError.invalid }
        return update
    }

    func prepare(for installed: URL) async throws -> StagedUpdate {
        let zip = try await UpdateNetwork.fetch(download)
        defer { try? FileManager.default.removeItem(at: zip) }
        return try StagedUpdate(manifest: self, archive: zip, installed: installed)
    }
}

/// All work up to the final exchange takes place in a private directory on the same volume.
final class StagedUpdate {
    private let folder: URL
    private let installed: URL
    private let original: Data
    private var candidate: URL
    private var manifest: UpdateManifest?
    private var preserve = false

    private init(installed: URL) throws {
        let files = FileManager.default
        guard installed.pathExtension == "app", !installed.pathComponents.contains("AppTranslocation"),
              files.isWritableFile(atPath: installed.deletingLastPathComponent().path) else { throw UpdateError.location }
        original = try Self.info(installed)
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: installed, create: true)
        else { throw UpdateError.location }
        self.installed = installed
        self.folder = folder
        candidate = folder.appendingPathComponent("Mejournal.app")
    }

    convenience init(manifest: UpdateManifest, archive: URL, installed: URL) throws {
        try self.init(installed: installed)
        self.manifest = manifest
        let zip = folder.appendingPathComponent("Mejournal.zip")
        try FileManager.default.copyItem(at: archive, to: zip)
        try manifest.verify(Data(contentsOf: zip, options: .mappedIfSafe))
        try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        let info = try Self.info(candidate)
        let release = try UpdateManifest.appInfo(info)
        guard release.version == manifest.version, release.build == manifest.build else { throw UpdateError.invalid }
        try Self.validate(candidate)
        // Keep the chosen design when installing a later release. Never carry
        // any executable or signature from the previous build into a new one.
        if let current = try? NativeIcons(app: installed, info: original), current.primary != .mark {
            let icons = try NativeIcons(app: candidate, info: info)
            if current.primary != icons.primary {
                try select(current.primary, from: icons, pack: icons.embedded())
            }
        }
    }

    static func changingIcon(to icon: AppIcon, installed: URL, currentKey: Data) async throws -> StagedUpdate {
        let stage = try StagedUpdate(installed: installed)
        let icons = try NativeIcons(app: installed, info: stage.original)
        guard currentKey == icons.publicKey, icons.primary != icon else { throw UpdateError.invalid }
        let pack = try await icons.load()
        try stage.select(icon, from: icons, pack: pack)
        return stage
    }

    private func select(_ icon: AppIcon, from icons: NativeIcons, pack: Data) throws {
        let archive = folder.appendingPathComponent("Icons.tar.xz")
        try pack.dropFirst(64).write(to: archive)
        let path = icon.rawValue + "/Mejournal.app"
        try Self.run("/usr/bin/tar", ["-xf", archive.path, "-C", folder.path, path])
        let variant = folder.appendingPathComponent(path)
        let selected = try NativeIcons(app: variant, info: Self.info(variant))
        guard selected.primary == icon, selected.publicKey == icons.publicKey,
              selected.version == icons.version, selected.build == icons.build else { throw UpdateError.invalid }
        try Self.validate(variant)
        try icons.cacheForNextLaunch(pack)
        candidate = variant
    }

    deinit {
        if !preserve { try? FileManager.default.removeItem(at: folder) }
    }

    private static func info(_ app: URL) throws -> Data {
        try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    }

    private static func validate(_ app: URL) throws {
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    private static func run(_ tool: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.invalid }
    }

    private func swap() -> Bool {
        renamex_np(installed.path, candidate.path, UInt32(RENAME_SWAP)) == 0
    }

    @MainActor
    func install() async throws {
        // Refuse a stale request after another instance switched or updated.
        guard try Self.info(installed) == original else { throw UpdateError.invalid }
        if let manifest {
            let current = try UpdateManifest.appInfo(original)
            guard manifest.isNewer(than: current.version, build: current.build) else { throw UpdateError.invalid }
        }
        guard swap() else { throw UpdateError.location }
        preserve = true
        do {
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            let app = try await NSWorkspace.shared.openApplication(at: installed, configuration: config)
            guard app.processIdentifier != getpid(), !app.isTerminated else { throw UpdateError.restart }
            preserve = false
            try? FileManager.default.removeItem(at: folder)
        } catch {
            guard swap() else { throw UpdateError.recovery(candidate) }
            preserve = false
            throw UpdateError.restart
        }
    }
}
