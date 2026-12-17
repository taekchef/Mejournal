import Foundation

struct Note: Equatable {
    /// Which paragraph the note hangs on, counted from 0 over the entry as it was written.
    var paragraph: Int
    var text: String
    /// The diary day the note itself was written on.
    var date: String
    /// UTF-16 offsets from the first paragraph's start. The end may be in a later paragraph.
    /// Equal offsets retain the note after the quoted text itself has been removed.
    var start: Int? = nil
    var end: Int? = nil

    var json: String {
        var out = "{ \"paragraph\": \(paragraph)"
        if let start = start, let end = end { out += ", \"start\": \(start), \"end\": \(end)" }
        return out + ", \"text\": \(Store.quoted(text)), \"date\": \(Store.quoted(date)) }"
    }
}

/// One diary day. `written` is only set for a 补记: an entry written for a day that had already gone by.
struct Entry: Equatable {
    var date: String
    var body: String = ""
    var written: String? = nil
    var notes: [Note] = []

    init(date: String, body: String = "", written: String? = nil, notes: [Note] = []) {
        self.date = date
        self.body = body
        self.written = written
        self.notes = notes
    }

    init?(json: String) {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let date = object["date"] as? String, Day(iso: date) != nil,
              let body = object["body"] as? String else { return nil }
        self.date = date
        self.body = body
        written = (object["written"] as? String).flatMap { $0 == date ? nil : $0 }
        notes = ((object["notes"] as? [Any]) ?? []).compactMap { raw in
            guard let item = raw as? [String: Any],
                  let paragraph = item["paragraph"] as? Int, paragraph >= 0,
                  let text = item["text"] as? String,
                  let date = item["date"] as? String, Day(iso: date) != nil else { return nil }
            var note = Note(paragraph: paragraph, text: text, date: date)
            if let start = item["start"] as? Int, let end = item["end"] as? Int, start >= 0, start <= end {
                note.start = start
                note.end = end
            }
            return note
        }
    }

    var json: String {
        var out = "{\n  \"date\": \(Store.quoted(date))"
        if let written = written { out += ",\n  \"written\": \(Store.quoted(written))" }
        out += ",\n  \"body\": \(Store.quoted(body))"
        if !notes.isEmpty {
            out += ",\n  \"notes\": [\n" + notes.map { "    " + $0.json }.joined(separator: ",\n") + "\n  ]"
        }
        return out + "\n}\n"
    }
}

/// Everything on disk lives in one folder the reader can open: one small file per day that has
/// content, plus the images those files point at. Days without content leave nothing behind.
final class Store {
    let root: URL
    private let files = FileManager.default

    init(root: URL) {
        self.root = root
    }

    static func defaultRoot() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mejournal", isDirectory: true)
    }

    static func quoted(_ string: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [string])) ?? Data("[\"\"]".utf8)
        return String(decoding: data, as: UTF8.self).dropFirst().dropLast()
            .replacingOccurrences(of: "\\/", with: "/")
    }

    private var entries: URL { root.appendingPathComponent("entries", isDirectory: true) }
    private var images: URL { root.appendingPathComponent("images", isDirectory: true) }

    func imageFolder(for day: Day) -> URL {
        images.appendingPathComponent(day.iso, isDirectory: true)
    }

    func imageURL(for path: String) -> URL {
        // Image paths are always written by this app as `<day>/<uuid>.<ext>`.
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, let day = Day(iso: String(parts[0])),
              parts[1].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else {
            return URL(fileURLWithPath: "/nonexistent/\(path)")
        }
        return imageFolder(for: day).appendingPathComponent(String(parts[1]))
    }

    /// Every day that has content, oldest first. Only file names are read.
    func days() -> [Day] {
        let names = (try? files.contentsOfDirectory(atPath: entries.path)) ?? []
        return names.compactMap { name in
            guard name.hasSuffix(".json") else { return nil }
            return Day(iso: String(name.dropLast(5)))
        }.sorted()
    }

    func read(_ day: Day) throws -> Entry? {
        let url = entries.appendingPathComponent(day.iso + ".json")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        guard let entry = Entry(json: String(decoding: data, as: UTF8.self)), entry.date == day.iso else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        return entry
    }

    func write(_ entry: Entry) throws {
        try files.createDirectory(at: entries, withIntermediateDirectories: true)
        try Data(entry.json.utf8).write(to: entries.appendingPathComponent(entry.date + ".json"), options: .atomic)
    }

    /// Removing the last content of a day removes the day, images included.
    func remove(_ day: Day) throws {
        let url = entries.appendingPathComponent(day.iso + ".json")
        do {
            try files.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
        try? files.removeItem(at: imageFolder(for: day))
    }

    /// Saves a pasted image under its day and returns the path the entry will reference.
    func addImage(_ data: Data, extension ext: String, for day: Day) throws -> String {
        let name = UUID().uuidString.lowercased() + "." + ext
        let folder = imageFolder(for: day)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return "\(day.iso)/\(name)"
    }

    func deleteImage(atPath path: String) {
        try? files.removeItem(at: imageURL(for: path))
    }

    static func referencedImages(in entry: Entry) -> Set<String> {
        var paths: Set<String> = []
        for line in RichText.parse(entry.body) {
            for run in line.runs {
                if case .image(let src) = run { paths.insert(src) }
            }
        }
        return paths
    }
}
