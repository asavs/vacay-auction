import SwiftUI
import VacayKit

/// All twelve months of the round's year, adaptive to width (1 column on iPhone, 3–4 on Mac).
struct YearCalendarView: View {
    let year: Int
    let model: RoundDetailViewModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(MonthGrid.year(year)) { grid in
                MonthGridView(grid: grid, model: model)
            }
        }
    }
}

struct MonthGridView: View {
    let grid: MonthGrid
    let model: RoundDetailViewModel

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
                                info: model.calendarInfo(for: day),
                                isSelected: model.isSelected(day),
                                isEnabled: model.isSelectable(day)) {
                            model.toggle(day)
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
    let action: () -> Void

    private var isFull: Bool { info?.full == true }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text("\(day.day)")
                    .font(.callout)
                    .strikethrough(isFull && !isSelected)
                if let count = info?.count, count > 0, !isFull {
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityText)
    }

    private var foreground: Color {
        if isSelected { return .white }
        if isFull { return .secondary }
        return isEnabled ? .primary : .secondary
    }

    private var background: Color {
        if isSelected { return .accentColor }
        if isFull { return .gray.opacity(0.2) }
        if (info?.count ?? 0) > 0 { return .orange.opacity(0.12) }
        return .clear
    }

    private var accessibilityText: String {
        var parts = [DateText.short(day)]
        if isSelected { parts.append("selected") }
        if isFull { parts.append("full") } else if let count = info?.count, count > 0 { parts.append("\(count) off") }
        return parts.joined(separator: ", ")
    }
}

struct CalendarLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            swatch(.accentColor, "Your pick")
            swatch(.orange.opacity(0.3), "Partly taken (count)")
            swatch(.gray.opacity(0.3), "Full")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(label)
        }
    }
}
