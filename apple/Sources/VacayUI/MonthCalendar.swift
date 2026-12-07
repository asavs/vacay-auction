import SwiftUI
import VacayKit
#if canImport(HorizonCalendar)
import HorizonCalendar
#endif

/// The round's calendar, one month at a time, January through December of the round's year.
///
/// A header row (previous chevron, month menu, next chevron) sits above one month. On iOS the
/// month is Airbnb's HorizonCalendar, paged horizontally so a swipe moves a month. On macOS,
/// where HorizonCalendar is not available, the same header drives a SwiftUI grid.
///
/// The same view serves the day picker (tap toggles a day) and the read-only calendars
/// (tap shows who is off). Each day is drawn by `DayCell` on both platforms.
struct MonthCalendar: View {
    let year: Int
    let days: [DayDate: CalendarDay]
    let isMarked: (DayDate) -> Bool
    let isEnabled: (DayDate) -> Bool
    /// Read-only calendars don't grey out days that do nothing when tapped.
    let readOnly: Bool
    let onTap: (DayDate) -> Void
    /// The short note after a month's name in the month menu ("3 picked", "3 days"), or nil.
    let monthNote: (Int) -> String?
    /// The marked days. Only used to tell the UIKit calendar when to redraw.
    let marks: Set<DayDate>

    @State private var month: Int
    #if canImport(HorizonCalendar)
    @StateObject private var proxy = CalendarViewProxy()
    #endif

    /// The day picker: tapping selects or deselects a day. Opens on the month of the earliest
    /// picked day (a returned or withdrawn bid comes back prefilled), otherwise January.
    init(year: Int, model: RoundDetailViewModel) {
        self.year = year
        days = model.calendarIndex
        isMarked = { model.isSelected($0) }
        isEnabled = { model.isSelectable($0) }
        readOnly = false
        onTap = { model.toggle($0) }
        let selection = model.selection
        marks = selection
        monthNote = { month in
            let count = selection.count { $0.year == year && $0.month == month }
            return count > 0 ? "\(count) picked" : nil
        }
        _month = State(initialValue: MonthCalendar.firstMonth(of: selection, in: year))
    }

    /// A read-only calendar: `marked` days are highlighted, and tapping a day that has names
    /// calls `showNames`. Opens on the month of the earliest marked day, otherwise January.
    init(year: Int, days: [DayDate: CalendarDay], marked: Set<DayDate>, showNames: @escaping (CalendarDay) -> Void) {
        self.year = year
        self.days = days
        isMarked = { marked.contains($0) }
        // Never disabled: a disabled day is dimmed, and nothing here is unavailable.
        isEnabled = { _ in true }
        readOnly = true
        onTap = { if let info = days[$0], !info.names.isEmpty { showNames(info) } }
        marks = marked
        monthNote = { month in
            let count = marked.count { $0.year == year && $0.month == month }
            return count > 0 ? "\(count) \(count == 1 ? "day" : "days")" : nil
        }
        _month = State(initialValue: MonthCalendar.firstMonth(of: marked, in: year))
    }

    private static func firstMonth(of dates: Set<DayDate>, in year: Int) -> Int {
        dates.filter { $0.year == year }.min()?.month ?? 1
    }

    var body: some View {
        VStack(spacing: 12) {
            MonthHeader(year: year, month: month, note: monthNote, go: go(to:))
            monthView
        }
    }

    // MARK: Layout

    /// The bidding grid keeps a stable height while dates are selected.
    nonisolated static let dayHeight: CGFloat = 44
    nonisolated static let dayMargin: CGFloat = 4
    nonisolated static let dayOfWeekHeight: CGFloat = 18
    static var monthHeight: CGFloat { dayOfWeekHeight + dayMargin + 6 * dayHeight + 5 * dayMargin }

    // MARK: Moving between months

    private func go(to newMonth: Int) {
        let target = min(12, max(1, newMonth))
        guard target != month else { return }
        #if canImport(HorizonCalendar)
        month = target
        proxy.scrollToMonth(containing: Self.date(year: year, month: target, day: 1),
                            scrollPosition: .firstFullyVisiblePosition, animated: true)
        #else
        withAnimation(.snappy(duration: 0.25)) { month = target }
        #endif
    }

    // MARK: iOS: HorizonCalendar

    #if canImport(HorizonCalendar)
    /// Gap between neighbouring months while swiping. Each month is inset by half of it on
    /// both sides, and the calendar is widened by the same amount, so the grid lines up
    /// with the header and legend at rest.
    private static let pageGutter: CGFloat = 10

    /// Gregorian, Sunday first, in the device's time zone; only used to talk to HorizonCalendar.
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        return calendar
    }()

    private static func date(year: Int, month: Int, day: Int) -> Date {
        gregorian.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private static func dayDate(_ day: DayComponents) -> DayDate? {
        DayDate(year: day.month.year, month: day.month.month, day: day.day)
    }

    /// What the UIKit calendar must redraw for.
    private struct Redraw: Hashable {
        let days: [DayDate: CalendarDay]
        let marks: Set<DayDate>
    }

    /// Width available to the month, measured; HorizonCalendar sizes days from it.
    @State private var width: CGFloat = 0

    /// Day sizes for a given width. HorizonCalendar takes sizes as aspect ratios of the day
    /// width, and only accepts ratios between 0.5 and 3, so very wide calendars (iPad) get
    /// taller days rather than a squashed grid.
    private struct Metrics {
        let dayRatio: CGFloat
        let dayOfWeekRatio: CGFloat
        let height: CGFloat

        init(width: CGFloat, weeks: Int) {
            let dayWidth = max(1, (width - 6 * MonthCalendar.dayMargin) / 7)
            dayRatio = min(3, max(0.5, MonthCalendar.dayHeight / dayWidth))
            dayOfWeekRatio = min(3, max(0.5, MonthCalendar.dayOfWeekHeight / dayWidth))
            height = (dayOfWeekRatio * dayWidth + MonthCalendar.dayMargin)
                + CGFloat(weeks) * dayRatio * dayWidth + CGFloat(weeks - 1) * MonthCalendar.dayMargin
        }
    }

    private var monthView: some View {
        Group {
            if width > 0 {
                let weeks = readOnly ? (MonthGrid(year: year, month: month).cells.count + 6) / 7 : 6
                horizonCalendar(Metrics(width: width, weeks: weeks))
            } else {
                Color.clear.frame(height: Self.monthHeight)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }

    private func horizonCalendar(_ metrics: Metrics) -> some View {
        CalendarViewRepresentable(
            calendar: Self.gregorian,
            visibleDateRange: Self.date(year: year, month: 1, day: 1)...Self.date(year: year, month: 12, day: 31),
            monthsLayout: .horizontal(options: HorizontalMonthsLayoutOptions(
                maximumFullyVisibleMonths: 1,
                scrollingBehavior: .paginatedScrolling(.init(
                    restingPosition: .atIncrementsOfCalendarWidth,
                    restingAffinity: .atPositionsAdjacentToPrevious)))),
            dataDependency: Redraw(days: days, marks: marks),
            proxy: proxy)
        .backgroundColor(.clear)
        .interMonthSpacing(0)
        .monthDayInsets(NSDirectionalEdgeInsets(top: 0, leading: Self.pageGutter / 2,
                                                bottom: 0, trailing: Self.pageGutter / 2))
        .horizontalDayMargin(Self.dayMargin)
        .verticalDayMargin(Self.dayMargin)
        .dayAspectRatio(metrics.dayRatio)
        .dayOfWeekAspectRatio(metrics.dayOfWeekRatio)
        // The month name lives in the header row above, so each page has no header of its own.
        // The label is what VoiceOver announces when it pages to the month.
        .monthHeaders { month in
            Color.clear
                .frame(height: 0)
                .accessibilityLabel(MonthGrid.monthNames[month.month - 1])
        }
        .dayOfWeekHeaders { _, weekdayIndex in
            Text(MonthGrid.weekdaySymbols[weekdayIndex])
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .days { day in
            if let date = Self.dayDate(day) {
                DayCell(day: date, info: days[date], isSelected: isMarked(date),
                        isEnabled: isEnabled(date), readOnly: readOnly)
            }
        }
        .onDaySelection { day in
            // The view model also refuses full, blocked and over-the-cap days itself.
            if let date = Self.dayDate(day), isEnabled(date) { onTap(date) }
        }
        .onDeceleratingEnd { visible in settle(on: visible) }
        .onDragEnd { visible, willDecelerate in
            if !willDecelerate { settle(on: visible) }
        }
        .onAppear {
            proxy.scrollToMonth(containing: Self.date(year: year, month: month, day: 1),
                                scrollPosition: .firstFullyVisiblePosition, animated: false)
        }
        // Widen by the gutter: the gutter sits half in each month, outside the grid's edges.
        // UIKit reports the height of a six-week month. Anchor its first row
        // to the top when the sheet shows a shorter month.
        .frame(height: metrics.height, alignment: .top)
        .clipped()
        .padding(.horizontal, -Self.pageGutter / 2)
    }

    /// After a swipe, the month now on screen becomes the header's month.
    private func settle(on visible: DayComponentsRange) {
        let lower = visible.lowerBound, upper = visible.upperBound
        // At rest only one month is visible; mid-scroll, take the one that shows more.
        let shown = lower.month == upper.month || lower.day <= 15 ? lower.month : upper.month
        if shown.year == year, shown.month != month { month = shown.month }
    }

    // MARK: macOS: SwiftUI grid

    #else
    private static func date(year: Int, month: Int, day: Int) -> DayDate {
        DayDate(year: year, month: month, day: day)!
    }

    private var monthView: some View {
        let grid = MonthGrid(year: year, month: month)
        let columns = Array(repeating: GridItem(.flexible(), spacing: Self.dayMargin), count: 7)
        return LazyVGrid(columns: columns, spacing: Self.dayMargin) {
            ForEach(Array(MonthGrid.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.caption2).foregroundStyle(.secondary)
                    .frame(height: Self.dayOfWeekHeight)
            }
            ForEach(Array(grid.cells.enumerated()), id: \.offset) { _, day in
                if let day {
                    Button { onTap(day) } label: {
                        DayCell(day: day, info: days[day], isSelected: isMarked(day),
                                isEnabled: isEnabled(day), readOnly: readOnly)
                            .frame(height: Self.dayHeight)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isEnabled(day))
                } else {
                    Color.clear.frame(height: Self.dayHeight)
                }
            }
        }
        .id(month)
        .frame(height: Self.monthHeight, alignment: .top)
    }
    #endif
}

/// Previous chevron, a menu button naming the month ("July 2027") that lists all twelve
/// months, next chevron. Chevrons are dimmed and do nothing at January and December.
private struct MonthHeader: View {
    let year: Int
    let month: Int
    let note: (Int) -> String?
    let go: (Int) -> Void

    /// One concrete fill for the chevrons and the menu button: a `.fill` style is drawn
    /// darker inside a Menu label than beside it.
    private static let fill = Color.gray.opacity(0.14)

    var body: some View {
        HStack {
            chevron("chevron.left", label: "Previous month", to: month - 1, enabled: month > 1)
            Spacer(minLength: 8)
            Menu {
                Picker("Month", selection: Binding(get: { month }, set: { go($0) })) {
                    ForEach(1...12, id: \.self) { m in
                        Text(menuTitle(m)).tag(m)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    // String(year): no thousands separator.
                    Text("\(MonthGrid.monthNames[month - 1]) \(String(year))")
                        .font(.body.weight(.semibold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(Self.fill))
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Month")
            .accessibilityValue(menuTitle(month))
            Spacer(minLength: 8)
            chevron("chevron.right", label: "Next month", to: month + 1, enabled: month < 12)
        }
    }

    /// "July, 3 picked", "July, 1 day", or just "July".
    private func menuTitle(_ m: Int) -> String {
        let name = MonthGrid.monthNames[m - 1]
        return note(m).map { "\(name), \($0)" } ?? name
    }

    private func chevron(_ symbol: String, label: String, to target: Int, enabled: Bool) -> some View {
        Button { go(target) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Self.fill))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
