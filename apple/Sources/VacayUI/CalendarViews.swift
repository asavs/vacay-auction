import SwiftUI
import VacayKit

/// All twelve months of the round's year, adaptive to width (1 column on iPhone, 3–4 on Mac).
///
/// The same grid serves the day picker (tap toggles a day) and the read-only calendars
/// (tap shows who is off). `marked` days are drawn in the accent colour.
struct YearCalendarView: View {
    let year: Int
    let days: [DayDate: CalendarDay]
    let isMarked: (DayDate) -> Bool
    let isEnabled: (DayDate) -> Bool
    /// Read-only calendars don't grey out days that do nothing when tapped.
    let readOnly: Bool
    let onTap: (DayDate) -> Void

    /// The day picker: tapping selects or deselects a day.
    init(year: Int, model: RoundDetailViewModel) {
        self.year = year
        days = model.calendarIndex
        isMarked = { model.isSelected($0) }
        isEnabled = { model.isSelectable($0) }
        readOnly = false
        onTap = { model.toggle($0) }
    }

    /// A read-only calendar: `marked` days are highlighted, and tapping a day that
    /// has names calls `showNames`.
    init(year: Int, days: [DayDate: CalendarDay], marked: Set<DayDate>, showNames: @escaping (CalendarDay) -> Void) {
        self.year = year
        self.days = days
        isMarked = { marked.contains($0) }
        // Never disabled: a disabled button is dimmed, and nothing here is unavailable.
        // Tapping a day with no names does nothing.
        isEnabled = { _ in true }
        readOnly = true
        onTap = { if let info = days[$0], !info.names.isEmpty { showNames(info) } }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(MonthGrid.year(year)) { grid in
                MonthGridView(grid: grid, calendar: self)
            }
        }
    }
}

struct MonthGridView: View {
    let grid: MonthGrid
    let calendar: YearCalendarView

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(grid.title).font(.subheadline.bold())
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(MonthGrid.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(Array(grid.cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayCell(day: day,
                                info: calendar.days[day],
                                isSelected: calendar.isMarked(day),
                                isEnabled: calendar.isEnabled(day),
                                readOnly: calendar.readOnly) {
                            calendar.onTap(day)
                        }
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
        }
    }
}

struct DayCell: View {
    let day: DayDate
    let info: CalendarDay?
    let isSelected: Bool
    let isEnabled: Bool
    var readOnly = false
    let action: () -> Void

    private var isBlocked: Bool { info?.blocked == true }
    private var isFull: Bool { info?.full == true && !isBlocked }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text("\(day.day)")
                    .font(.callout)
                    .strikethrough(isFull && !isSelected)
                if let count = info?.count, count > 0, !isFull, !isBlocked {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : .orange)
                } else {
                    Text(" ").font(.system(size: 9))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(foreground)
            .background(RoundedRectangle(cornerRadius: 6).fill(background))
            .overlay {
                if isBlocked && !isSelected {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.red.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityText)
    }

    private var foreground: Color {
        if isSelected { return .white }
        if isBlocked { return .red.opacity(0.7) }
        if isFull { return .secondary }
        return isEnabled || readOnly ? .primary : .secondary
    }

    private var background: Color {
        if isSelected { return .accentColor }
        if isBlocked { return .red.opacity(0.08) }
        if isFull { return .gray.opacity(0.2) }
        if (info?.count ?? 0) > 0 { return .orange.opacity(0.12) }
        return .clear
    }

    private var accessibilityText: String {
        var parts = [DateText.short(day)]
        if isSelected { parts.append("selected") }
        if isBlocked {
            parts.append("not available")
        } else if isFull {
            parts.append("full")
        } else if let count = info?.count, count > 0 {
            parts.append("\(count) off")
        }
        if let names = info?.names, !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }
}

struct CalendarLegend: View {
    /// What the accent-coloured days are: "Your pick", "Your days", "Requested".
    var markLabel = "Your pick"
    /// "Not available" is listed only when the round has blocked days.
    var showsBlocked = false

    var body: some View {
        // Four entries don't fit one line on a phone; fall back to two rows.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { entries }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    swatch(.accentColor, markLabel)
                    swatch(.orange.opacity(0.3), "Partly taken (count)")
                }
                GridRow {
                    swatch(.gray.opacity(0.3), "Full")
                    if showsBlocked { blockedSwatch }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var entries: some View {
        swatch(.accentColor, markLabel)
        swatch(.orange.opacity(0.3), "Partly taken (count)")
        swatch(.gray.opacity(0.3), "Full")
        if showsBlocked { blockedSwatch }
    }

    private var blockedSwatch: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.red.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.red.opacity(0.35), lineWidth: 1))
                .frame(width: 12, height: 12)
            Text("Not available")
        }
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(label)
        }
    }
}

/// A collapsible, read-only year calendar. Tapping a day that has names shows who is off.
struct ReadOnlyCalendar: View {
    let title: String
    let year: Int
    let days: [DayDate: CalendarDay]
    let marked: Set<DayDate>
    let markLabel: String
    @State private var isExpanded = false
    @State private var namesDay: CalendarDay?

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                if days.values.contains(where: { !$0.names.isEmpty }) {
                    Text("Tap a day to see who's off.").font(.caption).foregroundStyle(.secondary)
                }
                CalendarLegend(markLabel: markLabel, showsBlocked: days.values.contains(where: \.blocked))
                YearCalendarView(year: year, days: days, marked: marked) { namesDay = $0 }
            }
            .padding(.top, 8)
        } label: {
            Text(title).font(.headline)
        }
        .sheet(item: $namesDay) { day in
            WhoIsOffSheet(day: day)
        }
    }
}

/// Who is off on one day, from the server's `names`.
struct WhoIsOffSheet: View {
    let day: CalendarDay
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Who's off") {
                    ForEach(day.names, id: \.self) { Text($0) }
                }
            }
                .navigationTitle(DateText.long(day.date))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .frame(minWidth: 280, minHeight: 240)
    }
}
