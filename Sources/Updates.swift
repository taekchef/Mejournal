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
    private let checkItem = NSMenuItem(title: "检查更新…", action: #selector(checkNow), keyEquivalent: "")
    private let automaticItem = NSMenuItem(title: "自动检查更新", action: #selector(toggle), keyEquivalent: "")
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
        checkItem.title = "正在检查更新…"
        Task {
            defer {
                checking = false
                checkItem.title = "检查更新…"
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
                    alert.messageText = "Mejournal \(result.version) 已可更新"
                    alert.informativeText = "将下载新版，保存日记后重新打开 Mejournal。"
                    alert.addButton(withTitle: "更新并重启")
                    alert.addButton(withTitle: "稍后")
                    if alert.runModal() == .alertFirstButtonReturn { install() }
                } else {
                    message("已是最新版本", "当前版本为 Mejournal \(version)。")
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
        if downloading { title = "正在下载更新…" }
        else if staged != nil { title = "重启以完成更新" }
        else { title = "更新至 \(update.version) 并重启" }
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
            message("暂缓更新", reason)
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
        else { return "请先处理打开的对话框。" }
        if journal.composing != nil { return "有一条批注还没写完，请先保存或取消批注。" }
        if journal.editor.hasMarkedText() { return "请先完成正在输入的文字。" }
        if let feedback, feedback.sending || feedback.editor.hasMarkedText()
            || (feedback.titleField.currentEditor() as? NSTextView)?.hasMarkedText() == true
            || !feedback.titleField.stringValue.isEmpty
            || !feedback.editor.string.isEmpty || !feedback.metadata.isEmpty {
            return "反馈还没有发送完成，请先发送或清空草稿。"
        }
        guard journal.saveForRestart() else { return "日记尚未保存成功，请检查存储空间和文件夹权限。" }
        return nil
    }

    private func message(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "未能更新 Mejournal"
        alert.informativeText = (error as? UpdateError ?? .offline).localizedDescription
        alert.addButton(withTitle: "好")
        alert.addButton(withTitle: "前往官网")
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://taekchef.github.io/Mejournal/#download")!)
        }
    }
}
