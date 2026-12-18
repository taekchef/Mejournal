import AppKit

/// Scheduled checks never open a window or download an application.
@MainActor
final class Updates: NSObject, NSMenuItemValidation {
    private let defaults = UserDefaults.standard
    private let automaticKey = "MejournalAutomaticUpdates"
    private let checkedKey = "MejournalUpdateCheckedAt"
    private let cachedKey = "MejournalAvailableUpdate"
    private let day: TimeInterval = 24 * 60 * 60
    private var timer: Timer?
    private weak var journal: Journal?
    weak var feedback: SettingsWindow?
    private var checking = false
    private var downloading = false
    private(set) var restarting = false
    private var available: UpdateManifest?
    private var staged: StagedUpdate?
    private var accessory: NSTitlebarAccessoryViewController?
    private let checkItem = NSMenuItem(title: tr("checkUpdates"), action: #selector(checkNow), keyEquivalent: "")
    private let automaticItem = NSMenuItem(title: tr("autoUpdates"), action: #selector(toggle), keyEquivalent: "")
    private var automatic: Bool { defaults.object(forKey: automaticKey) as? Bool ?? true }
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    private var build: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    func addItems(to menu: NSMenu) {
        for item in [checkItem, automaticItem] {
            item.target = self
            menu.addItem(item)
        }
        automaticItem.state = automatic ? .on : .off
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        !restarting && !downloading && (menuItem === automaticItem || !checking)
    }

    func start(_ journal: Journal) {
        self.journal = journal
        if automatic, let data = defaults.data(forKey: cachedKey),
           let stored = try? UpdateManifest.read(data), stored.isNewer(than: version, build: build) {
            available = stored
            refresh()
        }
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        guard automatic, !checking, !downloading, staged == nil else { return }
        let last = defaults.object(forKey: checkedKey) as? Date ?? .distantPast
        let delay = last.addingTimeInterval(day).timeIntervalSinceNow
        timer = Timer.scheduledTimer(withTimeInterval: max(0, min(day, delay)), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.check(manual: false) }
        }
    }

    @objc private func toggle() {
        defaults.set(!automatic, forKey: automaticKey)
        automaticItem.state = automatic ? .on : .off
        if !automatic {
            available = nil
            staged = nil
            defaults.removeObject(forKey: cachedKey)
            defaults.removeObject(forKey: checkedKey)
            refresh()
        }
        schedule()
    }

    @objc private func checkNow() { check(manual: true) }

    private func check(manual: Bool) {
        guard (manual || automatic), !checking, !restarting else { return }
        if downloading || staged != nil {
            if manual { install() }
            return
        }
        timer?.invalidate()
        checking = true
        checkItem.title = tr("checking")
        Task {
            defer {
                checking = false
                checkItem.title = tr("checkUpdates")
                schedule()
            }
            do {
                let result = try await UpdateManifest.latest()
                guard automatic || manual, !downloading, staged == nil else { return }
                defaults.set(Date(), forKey: checkedKey)
                available = result.isNewer(than: version, build: build) ? result : nil
                defaults.set(try available.map { try JSONEncoder().encode($0) }, forKey: cachedKey)
                refresh()
                guard manual else { return }
                if available != nil {
                    let alert = NSAlert()
                    alert.messageText = tr("available", result.version)
                    alert.informativeText = tr("updateHelp")
                    alert.addButton(withTitle: tr("restart"))
                    alert.addButton(withTitle: tr("later"))
                    if alert.runModal() == .alertFirstButtonReturn { install() }
                } else {
                    message(tr("current"), tr("version", version))
                }
            } catch {
                if automatic { defaults.set(Date(), forKey: checkedKey) }
                if manual { showError(error) }
            }
        }
    }

    private func refresh() {
        guard let window = journal?.window else { return }
        if let accessory, let index = window.titlebarAccessoryViewControllers.firstIndex(of: accessory) {
            window.removeTitlebarAccessoryViewController(at: index)
        }
        accessory = nil
        guard let update = available else { return }
        let title: String
        if downloading { title = tr("downloading") }
        else if staged != nil { title = tr("finish") }
        else { title = tr("upgrade", update.version) }
        let button = PlainButton(title, .zero, size: 12)
        button.active = !downloading
        button.isEnabled = !downloading
        button.onTap = { [weak self] in self?.install() }
        let width = ceil((title as NSString).size(withAttributes: [.font: button.font!]).width) + 24
        button.frame = NSRect(x: 0, y: 0, width: width, height: 24)
        let controller = NSTitlebarAccessoryViewController()
        controller.layoutAttribute = .right
        controller.view = button
        window.addTitlebarAccessoryViewController(controller)
        accessory = controller
    }

    private func install() {
        guard let update = available, let journal, !downloading, !restarting else { return }
        if let reason = restartBlocker() {
            message(tr("paused"), reason)
            return
        }
        let revision = journal.editRevision
        downloading = true
        refresh()
        Task {
            defer {
                downloading = false
                if !restarting { refresh() }
                schedule()
            }
            do {
                if staged == nil {
                    staged = try await update.prepare(for: Bundle.main.bundleURL)
                }
                guard let ready = staged else { return }
                // Writing may have resumed while the download was in progress.
                guard NSApp.isActive, journal.editRevision == revision, restartBlocker() == nil else { return }
                restarting = true
                let visible = NSApp.windows.filter { $0.isVisible && $0.canBecomeKey }
                visible.forEach { $0.orderOut(nil) }
                do {
                    try await ready.install()
                } catch {
                    restarting = false
                    visible.reversed().forEach { $0.orderFront(nil) }
                    throw error
                }
                restarting = false
                NSApp.terminate(nil)
            } catch {
                staged = nil
                showError(error)
            }
        }
    }

    func restartBlocker() -> String? {
        guard let journal, NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.attachedSheet != nil })
        else { return tr("closeDialog") }
        if journal.composing != nil { return tr("draft") }
        if journal.editor.hasMarkedText() { return tr("composing") }
        if let feedback, feedback.sending || feedback.editor.hasMarkedText()
            || (feedback.titleField.currentEditor() as? NSTextView)?.hasMarkedText() == true
            || !feedback.titleField.stringValue.isEmpty
            || !feedback.editor.string.isEmpty || !feedback.metadata.isEmpty {
            return tr("unsent")
        }
        guard journal.saveForRestart() else { return tr("unsaved") }
        return nil
    }

    private func message(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: tr("ok"))
        alert.runModal()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = tr("updateFailed")
        alert.informativeText = (error as? UpdateError ?? .offline).localizedDescription
        alert.addButton(withTitle: tr("ok"))
        alert.addButton(withTitle: tr("website"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://taekchef.github.io/Mejournal/#download")!)
        }
    }
}
