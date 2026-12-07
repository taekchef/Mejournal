import AppKit

extension Journal: NSTextFieldDelegate {
    // MARK: - The box

    /// ⌘F: the calendar opens with its search box waiting for the first character.
    func openSearch() {
        openCalendar()
        isSearching = true
        page.layoutNow()
        window.makeFirstResponder(search.field)
        refreshSearch()
    }

    /// The page stays on whatever the search led to.
    func closeSearch() {
        guard isSearching else { return }
        searchTimer?.invalidate()
        isSearching = false
        matches = []
        hits = []
        currentHit = nil
        search.clear()
        search.position = nil
        search.canStep = false
        sheet.resultsList.rows = []
        sheet.resultsList.message = ""
        sheet.showsResults = false
        if window.firstResponder === search.field.currentEditor() {
            window.makeFirstResponder(editor.isEditable ? editor : nil)
        }
        decorate()
    }

    /// Forgets the words that were typed. The search stays open for the next ones.
    func clearSearch() {
        searchTimer?.invalidate()
        search.clear()
        refreshSearch()
    }

    func controlTextDidChange(_ notification: Notification) {
        // In the middle of choosing a Chinese character the letters are not the words yet.
        if (search.field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
        isSearching = true
        // The words are answered where the answer can be seen: typing brings the list up, with
        // the answer already in it rather than a blink of the grid first.
        if !isCalendarOpen {
            openCalendar()
            refreshSearch()
        }
        searchTimer?.invalidate()
        searchTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in self?.refreshSearch() }
    }

    /// Keys the box answers itself. Over the list, the arrows choose a row and Return opens it.
    /// Over the page, they step from hit to hit. Escape always goes back one step.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if sheet.showsResults { sheet.resultsList.openSelected() } else { step(shift ? -1 : 1) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            _ = cancel()
            return true
        case #selector(NSResponder.moveDown(_:)):
            if sheet.showsResults { sheet.resultsList.move(1) } else { step(1) }
            return true
        case #selector(NSResponder.moveUp(_:)):
            if sheet.showsResults { sheet.resultsList.move(-1) } else { step(-1) }
            return true
        default:
            return false
        }
    }

    // MARK: - What is found

    /// Looks again with every character that is typed. A date is recognised as it is being typed,
    /// so the list leads to a day from the first digit on; every entry with the words in it comes
    /// after, and is what the steps go through.
    func refreshSearch() {
        guard isSearching else { return }
        searchTimer?.invalidate()
        // The page on screen counts as it stands right now, saved or not.
        let documents = liveDocuments()
        let query = search.query
        let named = DateQuery.parse(query, today: today)
        matches = Search.matches(for: query, in: documents)
        flattenHits()
        if currentHit != nil, !matches.contains(where: { $0.day == day }) { currentHit = nil }
        sheet.resultsList.rows = rows(for: query, named: named, in: documents)
        sheet.showsResults = !query.trimmingCharacters(in: .whitespaces).isEmpty
        search.queryChanged()
        updateSearchPanel()
        decorate()
    }

    /// Every entry on disk, with the page on screen taking the place of its own file.
    private func liveDocuments() -> [Document] {
        // The diary is read for the first time when something is first looked for, not at launch.
        if !index.isLoaded { index.load() }
        var documents = index.documents
        documents.removeAll { $0.day == day }
        if !RichText.isEmpty(editor.attributedString()) {
            let live = Document(day: day, entry: entry ?? Entry(date: day.iso), text: editor.string as NSString)
            if let at = documents.firstIndex(where: { $0.day < day }) {
                documents.insert(live, at: at)
            } else {
                documents.append(live)
            }
        }
        return documents
    }

    /// Every single hit in reading order, as a place in `matches` and a place in its ranges.
    private func flattenHits() {
        hits = []
        for (number, match) in matches.enumerated() {
            for hit in match.ranges.indices { hits.append((number, hit)) }
        }
    }

    private func rows(for query: String, named: [DateQuery], in documents: [Document]) -> [ResultsList.Row] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else {
            sheet.resultsList.message = ""
            return []
        }
        var rows: [ResultsList.Row] = []
        var found: [(nearest: Day, days: [Day])] = []
        // First whatever the words names: a month, a year, or days.
        for candidate in named {
            switch candidate {
            case .month(let month):
                rows.append(scope(month.title, to: .month(month)))
            case .year(let year):
                rows.append(scope("\(year)年", to: .year(year)))
            case .day, .date, .dayNumber, .weekday:
                let days = candidate.days(today: today, written: written)
                found.append((days.first ?? Day(year: 1, month: 1, day: 1), days))
            }
        }
        // A number that reads two ways lists the nearer day first.
        for (_, days) in found.sorted(by: { $0.nearest > $1.nearest }) {
            for day in days where !rows.contains(where: { $0.target == .day(day) }) {
                rows.append(dayRow(day, in: documents))
            }
        }
        // Then every entry with the words in it.
        for match in matches where !rows.contains(where: { $0.target == .day(match.day) }) {
            rows.append(dayRow(match.day, in: documents))
        }
        sheet.resultsList.message = rows.isEmpty ? "没有找到「\(words)」" : ""
        return rows
    }

    private func scope(_ name: String, to target: ResultsList.Target) -> ResultsList.Row {
        ResultsList.Row(target: target, caption: NSAttributedString(string: ""), detail: Draw.text(name, size: 15, color: Theme.ink), isScope: true)
    }

    /// A day, and the words on it around the first hit. A day with nothing on it yet says what an
    /// empty page says; a day that has not come yet says nothing at all.
    private func dayRow(_ day: Day, in documents: [Document]) -> ResultsList.Row {
        let name = day.year == today.year ? "\(day.month)月\(day.day)日" : "\(day.year)年\(day.month)月\(day.day)日"
        let tint = day > today ? Theme.muted.withAlphaComponent(0.55) : Theme.muted
        let caption = Draw.text("\(name)  \(day.weekdayName)", size: 11, color: tint, kern: Face.kern(0.09, of: 11))
        guard let document = documents.first(where: { $0.day == day }) else {
            return ResultsList.Row(target: .day(day), caption: caption,
                                   detail: day > today ? NSAttributedString(string: "") : Draw.text(SheetView.idleWords(for: day, today: today), size: 14, color: Theme.faint))
        }
        let (text, hit) = Search.excerpt(of: document, hit: matches.first { $0.day == day }?.ranges.first)
        let detail = NSMutableAttributedString(string: text, attributes: [.font: Face.regular(14), .foregroundColor: Theme.ink])
        if let hit = hit { detail.addAttribute(.backgroundColor, value: Theme.mark, range: hit) }
        return ResultsList.Row(target: .day(day), caption: caption, detail: detail)
    }

    private func updateSearchPanel() {
        search.position = hits.isEmpty ? nil : ((currentHit ?? -1) + 1, hits.count)
        search.canStep = !hits.isEmpty
    }

    // MARK: - Going to what was found

    /// Keeps the chosen row in view as the choice moves down the list.
    func revealRow(_ index: Int) {
        let clip = sheet.results.contentView
        let top = sheet.resultsList.tops[safe: index] ?? 0
        let bottom = top + (sheet.resultsList.rows[safe: index]?.height ?? 0)
        var origin = clip.bounds.origin.y
        if top < origin { origin = top }
        if bottom > origin + clip.bounds.height { origin = bottom - clip.bounds.height }
        guard origin != clip.bounds.origin.y else { return }
        clip.setBoundsOrigin(NSPoint(x: 0, y: origin))
        sheet.results.reflectScrolledClipView(clip)
    }

    func open(_ target: ResultsList.Target) {
        switch target {
        case .day(let found):
            if let match = matches.firstIndex(where: { $0.day == found }), let hit = hits.firstIndex(where: { $0.match == match }) {
                goToHit(hit)
            } else {
                currentHit = nil
                show(found)
                updateSearchPanel()
            }
        case .month(let month):
            clearSearch()
            almanac.show(month)
        case .year(let year):
            clearSearch()
            almanac.show(year: year)
        }
    }

    func step(_ direction: Int) {
        guard !hits.isEmpty else { return }
        // With no hit current yet, "next" starts at the first and "previous" at the last.
        let base = currentHit ?? (direction > 0 ? -1 : 0)
        goToHit((base + direction + hits.count) % hits.count)
    }

    private func goToHit(_ index: Int) {
        guard hits.indices.contains(index) else { return }
        let target = hits[index]
        let found = matches[target.match]
        if found.day != day { show(found.day) }
        currentHit = index
        decorate()
        if let range = found.ranges[safe: target.hit] { editor.reveal(range) }
        updateSearchPanel()
        redrawOverlays()
    }

    // MARK: - Painting

    /// Paints what is not part of the text itself: the passages notes hang on, and search hits.
    func decorate() {
        isDecorating = true
        defer { isDecorating = false }
        guard let text = editor.textStorage else { return }
        if text.length > 0 {
            text.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: text.length))
            if !editor.isEditable {
                for note in notes {
                    if let range = noteRange(note) {
                        text.addAttribute(.backgroundColor, value: Theme.mark.withAlphaComponent(0.5), range: range)
                    }
                }
            }
            for (index, hit) in hits.enumerated() {
                guard let found = matches[safe: hit.match], let range = found.ranges[safe: hit.hit],
                      NSMaxRange(range) <= text.length, found.day == day else { continue }
                // The hit being looked at is told apart by a deeper wash, not by a frame around it.
                text.addAttribute(.backgroundColor, value: index == currentHit ? Theme.accent.withAlphaComponent(0.45) : Theme.mark, range: range)
            }
        }
    }
}
