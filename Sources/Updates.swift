import AppKit

enum UpdateSchedule {
    static let interval: TimeInterval = 4 * 60 * 60
    static let retry: TimeInterval = 15 * 60

    static func delay(since last: Date?, failed: Bool, launching: Bool, now: Date = Date()) -> TimeInterval {
        guard let last else { return 0 }
        let elapsed = now.timeIntervalSince(last)
        guard elapsed >= 0 else { return 0 }
        if launching && elapsed >= retry { return 0 }
        return max(0, (failed ? retry : interval) - elapsed)
    }
}

/// Scheduled checks never open a window or download an application.
@MainActor
final class Updates: NSObject, NSMenuItemValidation {
    private let defaults = UserDefaults.standard
    private let automaticKey = "MejournalAutomaticUpdates"
    private let checkedKey = "MejournalUpdateCheckedAt"
    private let failedKey = "MejournalUpdateCheckFailed"
    private let cachedKey = "MejournalAvailableUpdate"
    private var timer: Timer?
    private weak var journal: Journal?
    weak var feedback: SettingsWindow?
    private var checking = false
    private var downloading = false
    private var switchingIcon = false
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
        !restarting && !switchingIcon && !downloading && (menuItem === automaticItem || !checking)
    }

    func start(_ journal: Journal) {
        self.journal = journal
        if automatic, let data = defaults.data(forKey: cachedKey),
           let stored = try? UpdateManifest.read(data), stored.isNewer(than: version, build: build) {
            available = stored
            refresh()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        checkOnOpen()
    }

    func checkOnOpen() { schedule(launching: true) }

    @objc private func woke() { schedule() }

    private func schedule(launching: Bool = false) {
        timer?.invalidate()
        guard automatic, !checking, !downloading, !switchingIcon, !restarting, staged == nil else { return }
        let delay = UpdateSchedule.delay(since: defaults.object(forKey: checkedKey) as? Date,
                                         failed: defaults.bool(forKey: failedKey), launching: launching)
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] timer in
            Task { @MainActor in
                guard self?.timer === timer else { return }
                self?.check(manual: false)
            }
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
            defaults.removeObject(forKey: failedKey)
            refresh()
        }
        schedule()
    }

    @objc private func checkNow() { check(manual: true) }

    private func check(manual: Bool) {
        guard (manual || automatic), !checking, !switchingIcon, !restarting else { return }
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
                guard automatic || manual, !switchingIcon, !downloading, staged == nil else { return }
                defaults.set(Date(), forKey: checkedKey)
                defaults.removeObject(forKey: failedKey)
                available = result.isNewer(than: version, build: build) ? result : nil
                defaults.set(try available.map { try JSONEncoder().encode($0) }, forKey: cachedKey)
                refresh()
                guard manual else { return }
                if available != nil {
                    let alert = NSAlert()
                    alert.messageText = tr("available", result.version)
                    alert.informativeText = [result.releaseNotes, tr("updateHelp")].compactMap { $0 }.joined(separator: "\n\n")
                    alert.addButton(withTitle: tr("restart"))
                    alert.addButton(withTitle: tr("later"))
                    if alert.runModal() == .alertFirstButtonReturn { install() }
                } else {
                    let note = result.version == version && result.build == build ? result.releaseNotes : nil
                    message(tr("current"), [tr("version", version), note].compactMap { $0 }.joined(separator: "\n\n"))
                }
            } catch {
                if automatic {
                    defaults.set(Date(), forKey: checkedKey)
                    defaults.set(true, forKey: failedKey)
                }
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
        let button = UpdateButton(title, update: update)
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
        guard let update = available, let journal, !downloading, !switchingIcon, !restarting else { return }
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
                try await restart(using: ready)
            } catch {
                staged = nil
                showError(error)
            }
        }
    }


    private func restart(using ready: StagedUpdate) async throws {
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
    }

    static func iconPrompt(for icon: AppIcon) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = tr("iconConfirm", icon.title)
        alert.informativeText = tr("dockInfo")
        alert.icon = icon.preview
        alert.addButton(withTitle: tr("iconRestart"))
        alert.addButton(withTitle: tr("cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    func changeIcon(to icon: AppIcon, picker: IconPicker) {
        guard icon != .primary, !switchingIcon, !restarting, let journal else { return }
        guard !downloading else { message(tr("iconFailed"), tr("downloading")); return }
        if let reason = restartBlocker() {
            message(tr("iconFailed"), reason)
            return
        }
        switchingIcon = true
        guard Self.iconPrompt(for: icon).runModal() == .alertFirstButtonReturn else {
            switchingIcon = false
            schedule()
            return
        }
        picker.preparing = true
        let revision = journal.editRevision
        Task {
            defer {
                switchingIcon = false
                picker.preparing = false
                schedule()
            }
            do {
                guard let encoded = Bundle.main.infoDictionary?["MejournalIconKey"] as? String,
                      let key = Data(base64Encoded: encoded) else { throw UpdateError.invalid }
                let ready = try await StagedUpdate.changingIcon(to: icon, installed: Bundle.main.bundleURL, currentKey: key)
                // Loading an archive must never interrupt a new edit or a draft.
                guard NSApp.isActive, journal.editRevision == revision else {
                    message(tr("iconFailed"), tr("iconRetry"))
                    return
                }
                if let reason = restartBlocker() {
                    message(tr("iconFailed"), reason)
                    return
                }
                try await restart(using: ready)
            } catch {
                switch error {
                case UpdateError.location, UpdateError.recovery(_), UpdateError.offline:
                    message(tr("iconFailed"), error.localizedDescription)
                default:
                    message(tr("iconFailed"), tr("iconRetry"))
                }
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
