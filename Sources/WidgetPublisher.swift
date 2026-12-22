import AppKit
import WidgetKit

extension WidgetSnapshot.Excerpt {
    /// Only the first paragraph of prose belongs on the desktop. A note is never a substitute.
    init?(entry: Entry) {
        let plain = RichText.plainText(entry.body).replacingOccurrences(of: RichText.objectReplacement, with: " ")
        for paragraph in plain.split(whereSeparator: \.isNewline) {
            let words = paragraph.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !words.isEmpty else { continue }
            let prefix = words.prefix(144)
            self.init(date: entry.date, text: String(prefix) + (prefix.endIndex == words.endIndex ? "" : "…"))
            return
        }
        return nil
    }
}

extension WidgetSnapshot {
    static func make(today: Day, written: Set<Day>, colors: WidgetColors, entryStyle: WidgetEntryStyle = .titlePage, entryEnabled: Bool,
                     read: (Day) throws -> Entry?) -> Self {
        let dates = written.filter { $0 <= today && Month(today).contains($0) }.sorted().map(\.iso)
        var snapshot = Self(colors: colors, entryStyle: entryStyle, recorded: dates, entryEnabled: entryEnabled)
        if entryEnabled, written.contains(today) {
            guard let entry = try? read(today) else {
                snapshot.entryEnabled = false
                return snapshot
            }
            snapshot.excerpt = Excerpt(entry: entry)
        }
        return snapshot
    }
}

@MainActor
final class WidgetPublisher {
    private let journal: Journal
    private let preferences: WidgetPreferences
    private let location: URL
    private let queue = DispatchQueue(label: "com.changfenhuang.mejournal.widgets.publish", qos: .utility)
    private let writes = DispatchGroup()
    private var entryEnabled = false
    private var request = 0
    private var appearanceChange: DispatchWorkItem?

    init(journal: Journal, preferences: WidgetPreferences, location: URL) {
        self.journal = journal
        self.preferences = preferences
        self.location = location
        journal.onWidgetChange = { [weak self] in self?.publish() }
        preferences.onChange = { [weak self] in self?.scheduleAppearanceChange() }
    }

    // A drag in the system color panel produces many intermediate values.
    private func scheduleAppearanceChange() {
        appearanceChange?.cancel()
        let change = DispatchWorkItem { [weak self] in self?.publish() }
        appearanceChange = change
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: change)
    }

    /// Return immediately when up to date. Never block AppKit on a publisher
    /// that may itself need the main run loop while talking to WidgetKit.
    func finish(afterWriting completion: @escaping @MainActor @Sendable () -> Void) -> Bool {
        request += 1
        if appearanceChange != nil { publish() }
        guard writes.wait(timeout: .now()) == .timedOut else { return false }
        writes.notify(queue: queue) {
            // AppKit waits for the termination reply in its modal run loop.
            RunLoop.main.perform(inModes: [.modalPanel, .default]) {
                MainActor.assumeIsolated { completion() }
            }
        }
        return true
    }

    /// Only put private text into the cache while the user has the diary widget.
    func refresh() {
        request += 1
        let ticket = request
        WidgetCenter.shared.getCurrentConfigurations { [weak self] result in
            DispatchQueue.main.async {
                guard let self, ticket == self.request else { return }
                self.entryEnabled = (try? result.get().contains { $0.kind == JournalWidget.entry.kind }) == true
                self.publish()
            }
        }
    }

    private func publish() {
        appearanceChange?.cancel()
        appearanceChange = nil
        // Capture values on the main thread. Read, trim and atomically publish in save order.
        queue.async(group: writes) { [today = journal.today, written = journal.written, colors = preferences.colors,
                       entryStyle = preferences.entryStyle, entryEnabled, location, root = journal.store.root] in
            let next = WidgetSnapshot.make(today: today, written: written, colors: colors,
                                           entryStyle: entryStyle,
                                           entryEnabled: entryEnabled, read: Store(root: root).read)
            Self.update(next, today: today, at: location)
        }
    }

    private nonisolated static func update(_ next: WidgetSnapshot, today: Day, at location: URL) {
        do {
            let old = WidgetSnapshot.read(from: location)
            guard old != next else { return }
            try next.write(to: location)
            let statusChanged = old?.recorded.contains(today.iso) != next.recorded.contains(today.iso)
            for kind in JournalWidget.allCases {
                let changed: Bool
                switch kind {
                case .today: changed = statusChanged
                case .month: changed = old?.recorded != next.recorded
                case .entry: changed = statusChanged || old?.entryStyle != next.entryStyle || old?.excerpt != next.excerpt ||
                    old?.entryEnabled != next.entryEnabled
                }
                if changed || old?.colors[kind] != next.colors[kind] {
                    WidgetCenter.shared.reloadTimelines(ofKind: kind.kind)
                }
            }
        } catch {
            // Don't keep showing a stale excerpt if the cache could not be replaced.
            try? FileManager.default.removeItem(at: location)
            WidgetCenter.shared.reloadAllTimelines()
            NSLog("Mejournal widget snapshot unavailable (%ld)", (error as NSError).code)
        }
    }
}

extension Journal {
    /// Widget clicks must not discard a note draft, marked text, or an unsuccessful save.
    @discardableResult
    func openWidget(_ route: WidgetRoute) -> Bool {
        guard composing == nil, !editor.hasMarkedText(), saveForRestart() else { return false }
        let target: Day
        switch route {
        case .today, .month: target = today
        case .entry(let date):
            if let date, date > today || !written.contains(date) { return false }
            target = date ?? today
        }
        closeSearch()
        if day != target { show(target) }
        else { closeCalendar() }
        if route == .month {
            excerptOrigin = nil
            openCalendar()
        } else {
            focusPage()
        }
        return true
    }
}
