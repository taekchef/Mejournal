import AppKit
import UniformTypeIdentifiers

/// Everything that happens on the page: which day is showing, keeping it saved, and the things
/// that take its place (calendar, find bar, notes). The parts that are not the page itself live
/// in Journal+Calendar, Journal+Search and Journal+Notes.
final class Journal: NSObject, NSTextViewDelegate, NSWindowDelegate {
    let store: Store
    let index: SearchIndex
    let window: NSWindow
    let page = PageView()
    let notice = NoticeView()

    private let now: () -> Date
    private(set) var today: Day
    /// The day on screen.
    private(set) var day: Day
    /// What is on disk for that day. Nil while the page has no content.
    var entry: Entry?
    /// True while writing for a day that has already gone by.
    private(set) var isBackfill = false
    var notes: [Note] = []
    var written: Set<Day>

    var sheet: SheetView { page.sheet }
    var editor: Editor { sheet.editor }
    var almanac: Almanac { sheet.almanac }
    var search: SearchControl { sheet.search }
    /// The page's text as it stands, saved or not.
    var text: NSTextStorage { editor.textStorage! }
    let formatBar = FormatBar()
    let noteTrigger = NoteTrigger(frame: .zero)

    private var saveTimer: Timer?
    var searchTimer: Timer?
    private var rolloverTimer: Timer?
    private var needsSave = false
    private(set) var editRevision = 0
    var isDecorating = false
    var outsideClick: Any?
    var excerptOrigin: (level: Almanac.Level, scrollY: CGFloat)?

    // Search: every entry with the words in it, then every single hit in reading order.
    var matches: [Match] = []
    var hits: [(match: Int, hit: Int)] = []
    var currentHit: Int?
    /// Whether the search box is in play: it stays on the page and the hits are stepped through.
    var isSearching = false {
        didSet {
            guard isSearching != oldValue else { return }
            sheet.isSearching = isSearching
            page.needsLayout = true
        }
    }

    // Notes
    var composing: Int?
    var hoveredLine: Int?
    // Absolute UTF-16 ranges in the live editor. On disk, offsets are relative to a paragraph.
    var noteRanges: [NSRange?] = []
    var anchorsToRestore: [Int: Note] = [:]

    var onError: ((Error) -> Void)?
    var onWidgetChange: (() -> Void)?

    init(store: Store, now: @escaping () -> Date) {
        self.store = store
        self.index = SearchIndex(store: store)
        self.now = now
        let start = Clock.today(now: now())
        today = start
        day = start
        written = Set(store.days())
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        // Journal owns this window and reuses it for Dock and widget opens.
        window.isReleasedWhenClosed = false
        window.title = "Mejournal"
        window.titleVisibility = .hidden
        window.acceptsMouseMovedEvents = true
        window.titlebarAppearsTransparent = true
        // Narrow enough to keep in a corner, and no narrower than the first line needs.
        window.minSize = NSSize(width: 520, height: 360)
        window.tabbingMode = .disallowed
        window.backgroundColor = Theme.paper
        window.isOpaque = true
        window.delegate = self
        window.contentView = page
        page.addSubview(notice)

        sheet.addSubview(formatBar)
        page.document.addSubview(noteTrigger)
        noteTrigger.isHidden = true

        editor.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(restoreNoteAnchors),
                                               name: .NSUndoManagerDidUndoChange, object: nil)
        page.onHover = { [weak self] point in self?.hovered(at: point) }
        editor.onImage = { [weak self] data, ext in self?.addImage(data, extension: ext) }
        editor.onCancel = { [weak self] in self?.cancel() ?? false }
        sheet.dateButton.action = { [weak self] in self?.toggleCalendar() }
        sheet.returnButton.action = { [weak self] in self?.openCalendar() }
        sheet.onToday = { [weak self] in self?.goToday() }
        sheet.onDay = { [weak self] step in self?.stepDay(step) }
        sheet.onClick = { [weak self] point in self?.tappedPaper(point) }
        sheet.resultsList.onChanged = { [weak self] in self?.page.needsLayout = true }
        sheet.resultsList.onOpen = { [weak self] target in self?.open(target) }
        sheet.resultsList.onSelect = { [weak self] index in self?.revealRow(index) }
        almanac.onPick = { [weak self] day in self?.show(day) }
        almanac.grid.preview.read = { [store] day in try? store.read(day) }
        almanac.grid.preview.onOpen = { [weak self] day in self?.openExcerpt(day) }
        almanac.grid.preview.onChange = { [weak self] scrollY in
            guard let self else { return }
            self.almanac.grid.needsDisplay = true
            self.sheet.needsLayout = true
            self.page.needsLayout = true
            if !self.almanac.grid.preview.isHidden {
                self.page.layoutNow()
                if let scrollY {
                    self.page.document.scroll(NSPoint(x: 0, y: scrollY))
                }
            }
        }
        almanac.onChanged = { [weak self] in
            // Offer the current month only when it is outside the calendar.
            self?.updateHeader()
            self?.sheet.needsLayout = true
            self?.page.needsLayout = true
        }
        almanac.onCancel = { [weak self] in self?.cancel() }
        search.field.delegate = self
        search.onStep = { [weak self] direction in self?.step(direction) }
        search.onClear = { [weak self] in self?.clearSearch() }
        formatBar.onAction = { [weak self] action in self?.format(action) }
        noteTrigger.action = { [weak self] in self?.startNote() }

        page.onLayoutNotes = { [weak self] in self?.layoutNotes() }
        sheet.onLayout = { [weak self] in self?.positionOverlays() }
        onError = { [weak self] error in self?.notice.show(tr("failed", error.localizedDescription)) }
    }

    // MARK: - Showing a day

    /// Puts a day on the page. Nothing is written to disk until something is actually said.
    func show(_ newDay: Day) {
        excerptOrigin = nil
        flush()
        closeCalendar()
        formatBar.isHidden = true
        day = newDay
        isBackfill = newDay != today

        var loaded: Entry?
        do {
            loaded = try store.read(newDay)
        } catch {
            onError?(error)
        }
        entry = loaded
        noteRanges.removeAll()
        anchorsToRestore.removeAll()
        notes = loaded?.notes ?? []
        // Today is always open for writing. A past day with nothing on it is open too, so it can
        // be written late then and there, and one started today stays open for the rest of the
        // day. A past day that was written is only for reading.
        let editable = !isBackfill || loaded?.written == today.iso || RichText.isEmpty(loaded?.body ?? "")

        sheet.placeholder.say(SheetView.idleWords(for: newDay, today: today))
        editor.isEditable = editable
        // Whether the empty page shows its idle words depends on this, so lay it out again.
        sheet.needsLayout = true
        editor.typingAttributes = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())
        let content = NSMutableAttributedString(attributedString: RichText.attributed(loaded?.body ?? "") { [unowned self] path in self.loadImage(path) })
        if content.string.hasSuffix(RichText.objectReplacement) {
            content.append(NSAttributedString(string: "\n", attributes: RichText.attributes(InlineStyle(), paragraph: Paragraph.body())))
        }
        text.delegate = nil
        text.setAttributedString(content)
        text.delegate = editable ? self : nil
        window.undoManager?.removeAllActions()
        composing = nil
        hoveredLine = nil
        noteTrigger.isHidden = true
        currentHit = nil

        updateHeader()
        almanac.selected = day
        updateMargin()
        scroll(toTop: true)
        if editable { editor.caretAtEnd() } else { editor.setCaret(at: 0) }

        renderNotes()
        refreshSearch()
    }

    /// Read-only pages still handle pointer moves and selection. An active search
    /// or note keeps the keyboard until the reader returns to the page.
    func focusPage() {
        guard !isCalendarOpen, !isSearching || window.firstResponder !== search.field.currentEditor() else { return }
        if let composing, let composer = page.notes.cards[safe: composing] as? NoteComposer {
            composer.focus()
        } else {
            window.makeFirstResponder(editor)
        }
    }

    /// Return to the current entry on a page, or the current month in the calendar.
    func goToday() {
        if !isCalendarOpen {
            show(today)
        } else {
            clearSearch()
            almanac.showToday()
        }
    }

    /// The steps by the date: one day back or forward. Today is as far forward as it goes.
    func stepDay(_ step: Int) {
        show(day.adding(days: step))
    }

    func scroll(toTop: Bool) {
        let clip = page.scroll.contentView
        clip.setBoundsOrigin(NSPoint(x: 0, y: toTop ? 0 : max(0, clip.bounds.origin.y)))
        page.scroll.reflectScrolledClipView(clip)
        page.layoutNow()
    }

    func updateHeader() {
        sheet.dateButton.date = day
        sheet.returnButton.isHidden = excerptOrigin == nil || isCalendarOpen
        // On the page, the way back to today shows whenever the page is another day. In the
        // calendar it shows whenever today is out of view.
        sheet.todayButton.isHidden = isCalendarOpen ? almanac.showsToday : day == today
        // From today there is no day after to go to.
        sheet.nextDay.isEnabled = day < today
        // A page written for a day that had gone by looks like any other. Only the pointer is
        // told, resting on the date, when the words were really written.
        let writtenOn = editor.isEditable ? nil : entry?.written.flatMap(Day.init(iso:))
        sheet.dateButton.toolTip = writtenOn.map { tr("writtenOn", $0.shortTitle(relativeTo: day)) }
    }

    /// Only actual notes and open drafts need space on the right.
    func updateMargin() {
        page.notes.isHidden = isCalendarOpen || notes.isEmpty
        if isCalendarOpen {
            page.notes.clearHover()
            hoveredLine = nil
            noteTrigger.isHidden = true
        }
        page.needsLayout = true
    }

    /// The paper below the last line belongs to the page too: clicking there goes on writing.
    private func tappedPaper(_ point: NSPoint) {
        guard sheet.mode == .page, editor.isEditable, editor.frame.contains(point) else { return }
        window.makeFirstResponder(editor)
        editor.caretAtEnd()
    }

    // MARK: - Saving

    /// Writes the page out if it changed. Called whenever the reader looks away.
    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        var savedNotes = notes
        // The composer is only a preview until confirmed. An edit keeps its previous text.
        if let composing, savedNotes[safe: composing]?.text.isEmpty == true { savedNotes.remove(at: composing) }
        guard needsSave || savedNotes != (entry?.notes ?? []) else { return }
        save(notes: savedNotes)
    }

    func saveForRestart() -> Bool {
        flush()
        return !needsSave && notes == (entry?.notes ?? [])
    }

    private func contentChanged() {
        guard !isDecorating else { return }
        if editor.isEditable {
            hoveredLine = nil
            noteTrigger.isHidden = true
            editRevision &+= 1
            needsSave = true
            saveTimer?.invalidate()
            saveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in self?.flush() }
        }
        page.needsLayout = true
        sheet.needsLayout = true
        if isSearching {
            searchTimer?.invalidate()
            searchTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in self?.refreshSearch() }
        }
    }

    /// A confirmation can come before the first autosave. Write the body and notes together.
    private func save(notes: [Note]) {
        let before = entry.map { Store.referencedImages(in: $0) } ?? []
        do {
            if notes.isEmpty && RichText.isEmpty(text) {
                if entry != nil {
                    try store.remove(day)
                    entry = nil
                    written.remove(day)
                    index.update(nil, for: day)
                    almanac.written = written
                    onWidgetChange?()
                }
                needsSave = false
                return
            }
            var updated = entry ?? Entry(date: day.iso)
            var images = before
            // Note-only changes must leave the original HTML and backfill date untouched.
            if needsSave || entry == nil {
                let content = RichText.html(of: text)
                updated.body = content.html
                images = Set(content.images)
                updated.written = isBackfill ? today.iso : nil
            }
            updated.notes = notes
            try store.write(updated)
            needsSave = false
            for path in before where !images.contains(path) { store.deleteImage(atPath: path) }
            let wasListed = written.contains(day)
            entry = updated
            written.insert(day)
            index.update(updated, for: day)
            if !wasListed { almanac.written = written }
            updateHeader()
            onWidgetChange?()
        } catch {
            onError?(error)
        }
    }

    // MARK: - Pictures

    private func loadImage(_ path: String) -> ImageCell? {
        let cell = Images.load(fileURL: store.imageURL(for: path), path: path, columnWidth: SheetView.textWidth)
        cell?.column = editor.textContainer
        return cell
    }

    func addImage(_ data: Data, extension ext: String) {
        do {
            let path = try store.addImage(data, extension: ext, for: day)
            guard let cell = loadImage(path) else {
                store.deleteImage(atPath: path)
                throw Failure(message: tr("badImage"))
            }
            editor.insertImage(cell)
            // The picture's file already exists; the page that points at it should too.
            flush()
        } catch {
            onError?(error)
        }
    }

    func pickPicture() {
        guard editor.isEditable else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
        panel.message = tr("chooseImage")
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    self?.addImage(data, extension: url.pathExtension.lowercased())
                }
            }
        }
    }

    // MARK: - The 4 a.m. edge

    func startClock() {
        armRollover()
    }

    private func armRollover() {
        rolloverTimer?.invalidate()
        let timer = Timer(fire: Clock.nextRollover(after: now()), interval: 0, repeats: false) { [weak self] _ in self?.rolledOver() }
        RunLoop.main.add(timer, forMode: .common)
        rolloverTimer = timer
    }

    private func rolledOver() {
        let before = today
        today = Clock.today(now: now())
        almanac.today = today
        // Turn the page by itself only when nobody is in the middle of writing on it.
        if day == before, !editor.isEditable || RichText.isEmpty(editor.attributedString()) {
            show(today)
        } else {
            updateHeader()
        }
        armRollover()
        onWidgetChange?()
    }

    // MARK: - Window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        flush()
        return true
    }

    func windowDidResignKey(_ notification: Notification) {
        almanac.grid.clearHover()
        page.notes.clearHover()
        flush()
    }

    func reopen() {
        if !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Escape

    /// Closes whatever was opened last. Returns false when there was nothing to close.
    @discardableResult
    func cancel() -> Bool {
        if composing != nil {
            cancelComposition()
            return true
        }
        if isCalendarOpen, !search.query.trimmingCharacters(in: .whitespaces).isEmpty {
            // A step back: the words go, the calendar stays.
            clearSearch()
            return true
        }
        if isCalendarOpen {
            closeCalendar()
            return true
        }
        if isSearching {
            closeSearch()
            return true
        }
        if !formatBar.isHidden {
            formatBar.isHidden = true
            return true
        }
        if excerptOrigin != nil {
            openCalendar()
            return true
        }
        return false
    }

    func textDidChange(_ notification: Notification) {
        contentChanged()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        selectionChanged()
    }
}
