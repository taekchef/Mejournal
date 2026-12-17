import AppKit

extension Journal {
    var isCalendarOpen: Bool { sheet.mode == .calendar }

    func toggleCalendar() {
        if isCalendarOpen { closeCalendar() } else { openCalendar() }
    }

    func openExcerpt(_ day: Day) {
        let origin = (almanac.level, page.scroll.contentView.bounds.minY)
        closeSearch()
        show(day)
        excerptOrigin = origin
        updateHeader()
        sheet.needsLayout = true
    }

    /// The page turns into its calendar: the date gives way to a title and its search box, the
    /// words to the grid.
    func openCalendar() {
        guard !isCalendarOpen else { return }
        let origin = excerptOrigin
        excerptOrigin = nil
        flush()
        almanac.today = today
        almanac.written = written
        almanac.selected = day
        almanac.open(on: day, level: origin?.level ?? .days)
        formatBar.isHidden = true
        sheet.showsResults = false
        sheet.mode = .calendar
        updateHeader()
        updateMargin()
        scroll(toTop: true)
        if let origin { almanac.grid.restore(day, scrollY: origin.scrollY) }
        // The keyboard stays in the search box when it was there that something was typed.
        if window.firstResponder !== search.field.currentEditor() { window.makeFirstResponder(almanac.grid) }
        watchOutsideClicks()
    }

    func closeCalendar() {
        guard isCalendarOpen else { return }
        sheet.showsResults = false
        sheet.mode = .page
        // The box stays on the page only while there are hits on it to step through.
        if isSearching, matches.isEmpty { closeSearch() }
        updateHeader()
        updateMargin()
        if let monitor = outsideClick {
            NSEvent.removeMonitor(monitor)
            outsideClick = nil
        }
        focusPage()
    }

    /// A click anywhere but on the calendar puts it away.
    private func watchOutsideClicks() {
        guard outsideClick == nil else { return }
        outsideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, event.window === self.window, self.isCalendarOpen else { return event }
            let point = self.sheet.convert(event.locationInWindow, from: nil)
            let parts = [self.almanac.grid, self.almanac.grid.preview, self.almanac.title, self.almanac.previous, self.almanac.next,
                         self.sheet.todayButton, self.sheet.search, self.sheet.results]
            let onCalendar = parts.contains { !$0.isHidden && $0.frame.contains(point) }
            if !onCalendar { self.closeCalendar() }
            return event
        }
    }
}
