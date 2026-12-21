import AppKit

enum LaunchClock {
    /// Set on the first line of the program, to time how long the window took to appear.
    static var start = Date()
}

#if !SITE_SHOTS
@main
enum Launch {
    static func main() {
        LaunchClock.start = Date()
        let arguments = CommandLine.arguments
        let application = NSApplication.shared
        if arguments.contains("--selftest") {
            application.setActivationPolicy(.prohibited)
            exit(SelfTest.run() ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--snapshot") {
            exit(Snapshot.run(Array(arguments[(index + 1)...])))
        }
        application.setActivationPolicy(ProcessInfo.processInfo.environment["MEJOURNAL_BACKGROUND"] == nil ? .regular : .prohibited)
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var journal: Journal!
    private let icons = IconPicker()
    private let widgetPreferences = WidgetPreferences()
    private var widgets: WidgetPublisher?
    private var quitting = false
    private var pendingWidget: WidgetRoute?
    private lazy var settings = SettingsWindow(picker: icons, widgetPreferences: widgetPreferences)
    let updates = Updates()
    private var welcome: LetterWindow?
    private static let didStart = "MejournalDidStartWriting"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let environment = ProcessInfo.processInfo.environment
        let root = environment["MEJOURNAL_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Store.defaultRoot()
        let store = Store(root: root)
        // A launch made only to be measured leaves no trace: not even where the window was left.
        let measuring = environment["MEJOURNAL_BACKGROUND"] != nil
        let hadFrame = UserDefaults.standard.string(forKey: "NSWindow Frame Page") != nil

        let journal = Journal(store: store, now: Date.init)
        self.journal = journal
        NSApp.mainMenu = MenuBar.build(for: journal, delegate: self)
        icons.request = { [weak self] choice in
            guard let self, !self.quitting else { return }
            self.updates.changeIcon(to: choice, picker: self.icons)
        }
        if !measuring { journal.window.setFrameAutosaveName("Page") }
        if !hadFrame, !measuring { journal.window.center() }
        journal.show(journal.today)
        journal.startClock()

        if let marker = environment["MEJOURNAL_LAUNCH_MARKER"] {
            journal.page.onFirstDraw = {
                let now = Date()
                let text = String(format: "main %.1f ms\nclock %.3f\n", now.timeIntervalSince(LaunchClock.start) * 1000, now.timeIntervalSince1970)
                try? text.write(toFile: marker, atomically: true, encoding: .utf8)
            }
        }
        // MEJOURNAL_BACKGROUND runs the app to be measured: no Dock icon, nothing on screen.
        // The page is painted once, offscreen, and the clock stops when it has been.
        guard environment["MEJOURNAL_BACKGROUND"] == nil else {
            journal.window.setContentSize(NSSize(width: 920, height: 680))
            journal.page.layoutNow()
            let page = journal.page.bounds
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(page.width * 2), pixelsHigh: Int(page.height * 2),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            bitmap.size = page.size
            journal.page.cacheDisplay(in: journal.page.bounds, to: bitmap)
            return
        }
        updates.start(journal)
        if environment["MEJOURNAL_DATA_DIR"] == nil {
            DispatchQueue.main.async { [weak self] in self?.offerPreviousIcon() }
        }
        // Alternate libraries and offscreen runs never export data to the desktop.
        if environment["MEJOURNAL_DATA_DIR"] == nil, let url = WidgetSnapshot.location {
            widgets = WidgetPublisher(journal: journal, preferences: widgetPreferences, location: url)
            widgets?.refresh()
        }
        if let route = pendingWidget {
            pendingWidget = nil
            openWidget(route)
            return
        }
        // The system brings a normally launched app to the front by itself; one asked to open in
        // the background stays there.
        if UserDefaults.standard.bool(forKey: Self.didStart) {
            journal.window.makeKeyAndOrderFront(nil)
        } else {
            openLetter(nil)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !quitting else { return }
        widgets?.refresh()
        offerPreviousIcon()
    }

    // Older builds remembered a temporary Dock override. Let the user opt in
    // once before changing the installed app and its Finder icon.
    private func offerPreviousIcon() {
        let key = "MejournalAppIcon"
        guard journal != nil, NSApp.isActive, !quitting, !updates.restarting,
              ProcessInfo.processInfo.environment["MEJOURNAL_DATA_DIR"] == nil,
              ProcessInfo.processInfo.environment["MEJOURNAL_BACKGROUND"] == nil,
              let name = UserDefaults.standard.string(forKey: key) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        if AppIcon.primary == .mark, let icon = AppIcon(rawValue: name), icon != .mark {
            updates.changeIcon(to: icon, picker: icons)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let route = urls.compactMap(WidgetRoute.init(url:)).first else { return }
        if journal == nil { pendingWidget = route }
        else { openWidget(route) }
    }

    private func openWidget(_ route: WidgetRoute) {
        guard !updates.restarting, !quitting else { return }
        welcome?.window.orderOut(nil)
        journal.window.makeKeyAndOrderFront(nil)
        journal.openWidget(route)
        widgets?.refresh()
    }

    @objc func openLetter(_ sender: Any?) {
        guard !updates.restarting else { return }
        if welcome == nil {
            let letter = LetterWindow()
            letter.onWrite = { [weak self] in self?.startWriting() }
            welcome = letter
        }
        guard let letter = welcome else { return }
        if !letter.window.isVisible { letter.window.center() }
        letter.window.makeKeyAndOrderFront(nil)
    }

    private func startWriting() {
        UserDefaults.standard.set(true, forKey: Self.didStart)
        // Reopening the letter must not discard an unfinished margin note.
        if journal.composing == nil {
            journal.closeSearch()
            if journal.day != journal.today { journal.show(journal.today) }
            else { journal.closeCalendar() }
        }
        journal.window.makeKeyAndOrderFront(nil)
        journal.focusPage()
    }

    @objc func openSettings(_ sender: Any?) {
        guard !updates.restarting else { return }
        welcome?.guide.hide()
        updates.feedback = settings
        settings.present()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if updates.restarting { return .terminateCancel }
        if quitting { return .terminateLater }
        quitting = true
        journal.flush()
        guard let widgets, widgets.finish(afterWriting: {
            sender.reply(toApplicationShouldTerminate: true)
        }) else { return .terminateNow }
        return .terminateLater
    }

    func applicationDidResignActive(_ notification: Notification) {
        journal.flush()
    }

    /// Clicking the Dock icon brings the page back after its window was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !updates.restarting, !quitting else { return false }
        if let letter = welcome, letter.window.isVisible {
            letter.window.makeKeyAndOrderFront(nil)
        } else {
            if !journal.window.isVisible { updates.checkOnOpen() }
            journal.reopen()
        }
        return true
    }
}

enum MenuBar {
    private static func item(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [.command],
                             _ action: Selector?, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        item.target = target
        return item
    }

    private static func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @MainActor
    static func build(for journal: Journal, delegate: AppDelegate) -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: "Mejournal")
        app.addItem(item(tr("about"), "", [.command], #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        app.addItem(item(tr("settingsMenu"), ",", [.command], #selector(AppDelegate.openSettings(_:)), target: delegate))
        app.addItem(item(tr("letterMenu"), "", [], #selector(AppDelegate.openLetter(_:)), target: delegate))
        app.addItem(.separator())
        delegate.updates.addItems(to: app)
        app.addItem(.separator())
        let services = NSMenu(title: tr("services"))
        let servicesItem = submenu(tr("services"), services)
        app.addItem(servicesItem)
        NSApp.servicesMenu = services
        app.addItem(.separator())
        app.addItem(item(tr("hide"), "h", [.command], #selector(NSApplication.hide(_:))))
        app.addItem(item(tr("hideOthers"), "h", [.command, .option], #selector(NSApplication.hideOtherApplications(_:))))
        app.addItem(item(tr("showAll"), "", [.command], #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item(tr("quit"), "q", [.command], #selector(NSApplication.terminate(_:))))
        main.addItem(submenu("Mejournal", app))

        let edit = NSMenu(title: tr("edit"))
        edit.addItem(item(tr("undo"), "z", [.command], Selector(("undo:"))))
        edit.addItem(item(tr("redo"), "z", [.command, .shift], Selector(("redo:"))))
        edit.addItem(.separator())
        edit.addItem(item(tr("cut"), "x", [.command], #selector(NSText.cut(_:))))
        edit.addItem(item(tr("copy"), "c", [.command], #selector(NSText.copy(_:))))
        edit.addItem(item(tr("paste"), "v", [.command], #selector(NSText.paste(_:))))
        edit.addItem(item(tr("selectAll"), "a", [.command], #selector(NSText.selectAll(_:))))
        edit.addItem(.separator())
        edit.addItem(item(tr("findMenu"), "f", [.command], #selector(Journal.findMenu(_:)), target: journal))
        edit.addItem(item(tr("nextHit"), "g", [.command], #selector(Journal.findNextMenu(_:)), target: journal))
        edit.addItem(item(tr("prevHit"), "g", [.command, .shift], #selector(Journal.findPreviousMenu(_:)), target: journal))
        edit.addItem(.separator())
        edit.addItem(item(tr("insert"), "", [.command], #selector(Journal.insertPictureMenu(_:)), target: journal))
        main.addItem(submenu(tr("edit"), edit))

        let format = NSMenu(title: tr("format"))
        format.addItem(item(tr("bold"), "b", [.command], #selector(Journal.boldMenu(_:)), target: journal))
        format.addItem(item(tr("italic"), "i", [.command], #selector(Journal.italicMenu(_:)), target: journal))
        format.addItem(item(tr("underline"), "u", [.command], #selector(Journal.underlineMenu(_:)), target: journal))
        format.addItem(item(tr("strike"), "", [.command], #selector(Journal.strikeMenu(_:)), target: journal))
        format.addItem(.separator())
        format.addItem(item(tr("black"), "", [.command], #selector(Journal.inkMenu(_:)), target: journal))
        format.addItem(item(tr("red"), "", [.command], #selector(Journal.redInkMenu(_:)), target: journal))
        main.addItem(submenu(tr("format"), format))

        let diary = NSMenu(title: tr("journal"))
        diary.addItem(item(tr("today"), "t", [.command], #selector(Journal.showTodayMenu(_:)), target: journal))
        diary.addItem(item(tr("prevDay"), "[", [.command], #selector(Journal.dayBeforeMenu(_:)), target: journal))
        diary.addItem(item(tr("nextDay"), "]", [.command], #selector(Journal.dayAfterMenu(_:)), target: journal))
        diary.addItem(item(tr("pickDay"), "d", [.command], #selector(Journal.calendarMenu(_:)), target: journal))
        main.addItem(submenu(tr("journal"), diary))
        return main
    }
}

extension Journal {
    @objc func findMenu(_ sender: Any?) { openSearch() }
    @objc func findNextMenu(_ sender: Any?) { step(1) }
    @objc func findPreviousMenu(_ sender: Any?) { step(-1) }
    @objc func showTodayMenu(_ sender: Any?) { show(today) }
    @objc func dayBeforeMenu(_ sender: Any?) { show(day.adding(days: -1)) }
    @objc func dayAfterMenu(_ sender: Any?) { show(day.adding(days: 1)) }
    @objc func calendarMenu(_ sender: Any?) { toggleCalendar() }
    @objc func insertPictureMenu(_ sender: Any?) { pickPicture() }
    @objc func boldMenu(_ sender: Any?) { bold() }
    @objc func italicMenu(_ sender: Any?) { italic() }
    @objc func underlineMenu(_ sender: Any?) { underline() }
    @objc func strikeMenu(_ sender: Any?) { strike() }
    @objc func inkMenu(_ sender: Any?) { ink() }
    @objc func redInkMenu(_ sender: Any?) { redInk() }

    var isWriting: Bool { window.firstResponder === editor && editor.isEditable }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard NSApp.keyWindow === window else { return false }
        switch menuItem.action {
        case #selector(findNextMenu(_:)), #selector(findPreviousMenu(_:)):
            return isSearching
        case #selector(dayAfterMenu(_:)):
            return day < today
        case #selector(calendarMenu(_:)):
            return !isCalendarOpen
        case #selector(insertPictureMenu(_:)), #selector(boldMenu(_:)), #selector(italicMenu(_:)),
             #selector(underlineMenu(_:)), #selector(strikeMenu(_:)), #selector(inkMenu(_:)), #selector(redInkMenu(_:)):
            return isWriting
        default:
            return true
        }
    }
}
