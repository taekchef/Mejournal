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
    let noteTrigger = TextButton("+ 批注")

    private var saveTimer: Timer?
    var searchTimer: Timer?
    private var rolloverTimer: Timer?
    private var needsSave = false
    var isDecorating = false
    var outsideClick: Any?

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
    var hoveredParagraph: Int?
    var noteAnchors: [CGFloat?] = []

    var onError: ((Error) -> Void)?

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

        window.title = "Mejournal"
        window.titleVisibility = .hidden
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
        page.notes.content.addSubview(noteTrigger)
        noteTrigger.isHidden = true
        noteTrigger.paddingX = 7
        noteTrigger.size = 11
        noteTrigger.color = Theme.accent
        noteTrigger.hoverColor = Theme.ink

        editor.delegate = self
        editor.onContentChange = { [weak self] in self?.contentChanged() }
        editor.onSelectionChange = { [weak self] in self?.selectionChanged() }
        editor.onHoverParagraph = { [weak self] index in self?.hovered(index) }
        editor.onImage = { [weak self] data, ext in self?.addImage(data, extension: ext) }
        editor.onCancel = { [weak self] in self?.cancel() ?? false }
        sheet.dateButton.action = { [weak self] in self?.toggleCalendar() }
        sheet.onToday = { [weak self] in self?.goToday() }
        sheet.onDay = { [weak self] step in self?.stepDay(step) }
        sheet.onWriteLate = { [weak self] in self?.startLateWrite() }
        sheet.onClick = { [weak self] point in self?.tappedPaper(point) }
        sheet.resultsList.onChanged = { [weak self] in self?.page.needsLayout = true }
        sheet.resultsList.onOpen = { [weak self] target in self?.open(target) }
        sheet.resultsList.onSelect = { [weak self] index in self?.revealRow(index) }
        almanac.onPick = { [weak self] day in self?.show(day) }
        almanac.onChanged = { [weak self] in
            // "今天" depends on whether the calendar has today in view.
            self?.updateHeader()
            self?.page.needsLayout = true
        }
        almanac.onCancel = { [weak self] in self?.cancel() }
        search.field.delegate = self
        search.onStep = { [weak self] direction in self?.step(direction) }
        search.onClear = { [weak self] in self?.clearSearch() }
        formatBar.onAction = { [weak self] action in self?.format(action) }
        noteTrigger.action = { [weak self] in self?.startNote() }

        page.onScroll = { [weak self] in self?.redrawOverlays() }
        sheet.onLayout = { [weak self] in self?.positionOverlays() }
        onError = { [weak self] error in self?.notice.show("操作未完成：\(error.localizedDescription)") }
    }

    // MARK: - Showing a day

    /// Puts a day on the page. Nothing is written to disk until something is actually said.
    func show(_ newDay: Day) {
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
        notes = loaded?.notes ?? []
        // Today is always open for writing. A past day is open only while a late start on it,
        // made today, is being written; one that went by unwritten waits to be asked.
        let editable = !isBackfill || loaded?.written == today.iso
        sheet.offersLateWrite = isBackfill && loaded == nil

        editor.isEditable = editable
        editor.typingAttributes = RichText.attributes(InlineStyle(), paragraph: Paragraph.body())
        let content = NSMutableAttributedString(attributedString: RichText.attributed(loaded?.body ?? "") { [unowned self] path in self.loadImage(path) })
        if content.string.hasSuffix(RichText.objectReplacement) {
            content.append(NSAttributedString(string: "\n", attributes: RichText.attributes(InlineStyle(), paragraph: Paragraph.body())))
        }
        text.setAttributedString(content)
        window.undoManager?.removeAllActions()
        composing = nil
        hoveredParagraph = nil
        currentHit = nil

        updateHeader()
        almanac.selected = day
        updateMargin()
        scroll(toTop: true)
        if editable { editor.caretAtEnd() }

        decorate()
        renderNotes()
        refreshSearch()
        if editable {
            window.makeFirstResponder(editor)
        } else if window.firstResponder === editor {
            window.makeFirstResponder(nil)
        }
    }

    /// "今天" brings today's page, or today's month when the calendar has wandered off it.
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

    /// A day that went by unwritten is opened for writing only when asked.
    func startLateWrite() {
        guard !editor.isEditable, entry == nil, isBackfill else { return }
        editor.isEditable = true
        updateHeader()
        updateMargin()
        // The offer goes with the page's next layout; make that now, so the two never show at once.
        sheet.needsLayout = true
        page.layoutNow()
        window.makeFirstResponder(editor)
        editor.caretAtEnd()
    }

    func scroll(toTop: Bool) {
        let clip = page.scroll.contentView
        clip.setBoundsOrigin(NSPoint(x: 0, y: toTop ? 0 : max(0, clip.bounds.origin.y)))
        page.scroll.reflectScrolledClipView(clip)
        page.layoutNow()
    }

    func updateHeader() {
        sheet.dateButton.date = day
        // On the page, "今天" shows whenever the page is another day. In the calendar it shows
        // whenever today is out of view, so there is always a way back.
        sheet.todayButton.isHidden = isCalendarOpen ? almanac.showsToday : day == today
        // From today there is no day after to go to.
        sheet.nextDay.isEnabled = day < today
        // A page written for a day that had gone by looks like any other. Only the pointer is
        // told, resting on the date, when the words were really written.
        let writtenOn = editor.isEditable ? nil : entry?.written.flatMap(Day.init(iso:))
        sheet.dateButton.toolTip = writtenOn.map { "写于" + $0.shortTitle(relativeTo: day) }
    }

    /// The margin for notes is there while a past page with words on it is being read. It steps
    /// aside for the calendar, which needs the whole width.
    func updateMargin() {
        let reading = !editor.isEditable && sheet.mode == .page && !RichText.isEmpty(editor.attributedString())
        page.notes.isHidden = !reading
        // The page decides, from how wide the window is, whether there is room for the margin.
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
        guard needsSave else { return }
        needsSave = false
        save()
    }

    private func contentChanged() {
        guard !isDecorating else { return }
        if editor.isEditable {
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

    private func save() {
        let before = entry.map { Store.referencedImages(in: $0) } ?? []
        do {
            // A page with nothing on it is not a diary entry and leaves no file behind.
            if RichText.isEmpty(text) {
                if entry != nil {
                    try store.remove(day)
                    for path in before { store.deleteImage(atPath: path) }
                    entry = nil
                    written.remove(day)
                    index.update(nil, for: day)
                    almanac.written = written
                    sheet.offersLateWrite = isBackfill
                }
                return
            }
            let (html, images) = RichText.html(of: text)
            var updated = entry ?? Entry(date: day.iso)
            updated.body = html
            updated.written = isBackfill ? today.iso : nil
            updated.notes = notes
            try store.write(updated)
            for path in before where !images.contains(path) { store.deleteImage(atPath: path) }
            let wasListed = written.contains(day)
            entry = updated
            written.insert(day)
            index.update(updated, for: day)
            if !wasListed { almanac.written = written }
            updateHeader()
        } catch {
            needsSave = true
            onError?(error)
        }
    }

    // MARK: - Pictures

    private func loadImage(_ path: String) -> ImageCell? {
        Images.load(fileURL: store.imageURL(for: path), path: path, columnWidth: max(200, editor.textContainer?.size.width ?? SheetView.textWidth))
    }

    func addImage(_ data: Data, extension ext: String) {
        do {
            let path = try store.addImage(data, extension: ext, for: day)
            guard let cell = loadImage(path) else {
                store.deleteImage(atPath: path)
                throw Failure(message: "这张图片读不出来")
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
        panel.message = "选择要贴进这一天的图片"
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
    }

    // MARK: - Window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        flush()
        return true
    }

    func windowDidResignKey(_ notification: Notification) {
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
        return false
    }

    func textDidChange(_ notification: Notification) {
        contentChanged()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        selectionChanged()
    }
}
