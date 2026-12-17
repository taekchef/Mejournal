import AppKit

/// Anonymous reads only. Only the signed version number determines the release URL.
private final class UpdateNetwork: NSObject, URLSessionTaskDelegate {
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
    private let candidate: URL
    private let manifest: UpdateManifest
    private var preserve = false

    init(manifest: UpdateManifest, archive: URL, installed: URL) throws {
        let files = FileManager.default
        guard installed.pathExtension == "app", !installed.pathComponents.contains("AppTranslocation"),
              files.isWritableFile(atPath: installed.deletingLastPathComponent().path),
              let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: installed, create: true)
        else { throw UpdateError.location }

        self.installed = installed
        self.manifest = manifest
        self.folder = folder
        candidate = folder.appendingPathComponent("Mejournal.app")
        do {
            let zip = folder.appendingPathComponent("Mejournal.zip")
            try files.copyItem(at: archive, to: zip)
            try manifest.verify(Data(contentsOf: zip, options: .mappedIfSafe))
            try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
            let info = try Self.info(candidate)
            guard info.version == manifest.version, info.build == manifest.build else { throw UpdateError.invalid }
            try Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", candidate.path])
            try files.removeItem(at: zip)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    deinit {
        if !preserve { try? FileManager.default.removeItem(at: folder) }
    }

    private static func info(_ app: URL) throws -> (version: String, build: Int) {
        try UpdateManifest.appInfo(Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")))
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
        // Another instance or a manual install may have updated the app during the download.
        let current = try Self.info(installed)
        guard manifest.isNewer(than: current.version, build: current.build) else { throw UpdateError.invalid }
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
