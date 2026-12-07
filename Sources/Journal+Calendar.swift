import AppKit

extension Journal {
    var isCalendarOpen: Bool { sheet.mode == .calendar }

    func toggleCalendar() {
        if isCalendarOpen { closeCalendar() } else { openCalendar() }
    }

    /// The page turns into its calendar: the date gives way to a title and its search box, the
    /// words to the grid.
    func openCalendar() {
        guard !isCalendarOpen else { return }
        flush()
        almanac.today = today
        almanac.written = written
        almanac.selected = day
        almanac.open(on: day)
        formatBar.isHidden = true
        sheet.showsResults = false
        sheet.mode = .calendar
        updateHeader()
        updateMargin()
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
        // Hand the keyboard back to the page if the calendar was holding it.
        if editor.isEditable, window.firstResponder === almanac.grid { window.makeFirstResponder(editor) }
    }

    /// A click anywhere but on the calendar puts it away.
    private func watchOutsideClicks() {
        guard outsideClick == nil else { return }
        outsideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, event.window === self.window, self.isCalendarOpen else { return event }
            let point = self.sheet.convert(event.locationInWindow, from: nil)
            let parts = [self.almanac.grid, self.almanac.title, self.almanac.previous, self.almanac.next,
                         self.sheet.returnButton, self.sheet.search, self.sheet.results]
            let onCalendar = parts.contains { !$0.isHidden && $0.frame.contains(point) }
            if !onCalendar { self.closeCalendar() }
            return event
        }
    }
}
