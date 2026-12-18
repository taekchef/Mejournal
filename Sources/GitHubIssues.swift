import Foundation

/// Only text from the feedback form can enter a request. Neither the editor nor the
/// journal's storage is available here.
struct FeedbackIssue: Codable, Equatable {
    let title: String
    let body: String

    init?(subject: String, text: String, topics: [String]) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return nil }
        let heading = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        var details = message
        if heading.isEmpty {
            let stop = message.indices.first { index in
                let ch = message[index]
                if ch.isNewline || "。？！?!".contains(ch) { return true }
                let next = message.index(after: index)
                return ch == "." && (next == message.endIndex || message[next].isWhitespace)
            }
            let end = stop.map { message.index(after: $0) } ?? message.endIndex
            let first = message[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            // A single long paragraph should not become the entire issue title.
            title = String(first.prefix(256))
            if first == title {
                details = message[end...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } else {
            title = heading
        }
        body = [topics.joined(separator: " · "), details].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

struct PostedIssue: Decodable {
    let number: Int
    var url: URL { GitHubIssues.issuesPage.appendingPathComponent(String(number)) }
}

enum FeedbackError: Error {
    case signIn, denied, disabled, invalid, limited, uncertain

    var message: String {
        switch self {
        case .signIn: return tr("signIn")
        case .denied: return tr("denied")
        case .disabled: return tr("disabled")
        case .invalid: return tr("invalid")
        case .limited: return tr("limited")
        case .uncertain: return tr("uncertain")
        }
    }
}

enum GitHubIssues {
    typealias Publisher = (FeedbackIssue, String?) async throws -> PostedIssue
    static let repository = "taekchef/Mejournal"
    static let endpoint = "repos/\(repository)/issues"
    static let issuesPage = URL(string: "https://github.com/\(repository)/issues")!
    static let cli: URL? = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
        .map { URL(fileURLWithPath: $0) }

    static func publish(_ issue: FeedbackIssue, token: String?) async throws -> PostedIssue {
        let data = try JSONEncoder().encode(issue)
        if let token {
            return try await post(data, token: token)
        }
        guard let cli else { throw FeedbackError.signIn }
        return try await Task.detached(priority: .userInitiated) {
            try runCLI(cli, data: data)
        }.value
    }

    static func receipt(status: Int, data: Data) throws -> PostedIssue {
        switch status {
        case 201:
            guard let receipt = try? JSONDecoder().decode(PostedIssue.self, from: data),
                receipt.number > 0
            else { throw FeedbackError.uncertain }
            return receipt
        case 401: throw FeedbackError.signIn
        case 403: throw FeedbackError.denied
        case 404, 410: throw FeedbackError.disabled
        case 400, 413, 422: throw FeedbackError.invalid
        case 429: throw FeedbackError.limited
        default: throw FeedbackError.uncertain
        }
    }

    /// gh handles its own credentials. Do not read a token from the user's keychain
    /// or expose the submitted text on the command line.
    static func runCLI(_ executable: URL, data: Data) throws -> PostedIssue {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = [
            "api", "--hostname", "github.com", "--method", "POST", endpoint,
            "--input", "-", "--include",
        ]
        process.environment = [
            "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
            "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1",
        ]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { throw FeedbackError.signIn }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
        defer { timeout.cancel() }
        // An unauthenticated gh may close its input early. Always inspect its exit status.
        try? writer.write(contentsOf: data)
        try? writer.close()
        let response = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        if process.terminationStatus == 4 { throw FeedbackError.signIn }
        let raw = String(decoding: response, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        guard raw.hasPrefix("HTTP/"), let split = raw.range(of: "\n\n"),
            let code = raw.prefix(40).split(whereSeparator: { $0.isWhitespace }).dropFirst().first.flatMap({ Int($0) }
            )
        else {
            throw FeedbackError.uncertain
        }
        return try receipt(status: code, data: Data(raw[split.upperBound...].utf8))
    }

    /// An explicitly provided personal token is used for this single request only.
    static func post(_ data: Data, token: String, configuration: URLSessionConfiguration = .ephemeral) async throws
        -> PostedIssue
    {
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw FeedbackError.signIn
        }
        var request = URLRequest(url: URL(string: "https://api.github.com/\(endpoint)")!)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Mejournal-macOS", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 45
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (responseData, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return try receipt(status: code, data: responseData)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
