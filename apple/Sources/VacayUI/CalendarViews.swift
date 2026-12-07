import SwiftUI
import VacayKit

/// How one day looks, in every calendar and on every platform (see `MonthCalendar`).
/// Not a button: the calendar around it handles taps.
struct DayCell: View {
    let day: DayDate
    let info: CalendarDay?
    let isSelected: Bool
    let isEnabled: Bool
    var readOnly = false

    private var isBlocked: Bool { info?.blocked == true }
    private var isFull: Bool { info?.full == true && !isBlocked }

    var body: some View {
        VStack(spacing: 0) {
            Text("\(day.day)")
                .font(.callout)
                .strikethrough(isFull && !isSelected)
            if !isSelected, let count = info?.count, count > 0, !isFull, !isBlocked {
                Text("\(count)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 34, maxHeight: .infinity)
        .foregroundStyle(foreground)
        .background(RoundedRectangle(cornerRadius: 6).fill(background))
        .overlay {
            if isBlocked && !isSelected {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.red.opacity(0.35), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(readOnly ? [] : .isButton)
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
    /// What the accent-coloured days are: "Selected", "Your days", "Requested".
    var markLabel = "Selected"
    /// "Not available" is listed only when the round has blocked days.
    var showsBlocked = false

    var body: some View {
        // Four entries don't fit one line on a phone; fall back to two rows.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { entries }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    swatch(.accentColor, markLabel)
                    swatch(.orange.opacity(0.3), "Partly booked")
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
        swatch(.orange.opacity(0.3), "Partly booked")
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

struct TeamCalendarSheet: View {
    let calendar: ReadOnlyCalendar
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var contentHeight: CGFloat = 440
    #endif

    var body: some View {
        #if os(iOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Team calendar").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Close calendar")
                }
                calendar
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .onGeometryChange(for: CGFloat.self, of: { ceil($0.size.height) }) { height in
                if height > 0 { contentHeight = height }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        #else
        NavigationStack {
            ScrollView { calendar.padding() }
                .navigationTitle("Team calendar")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 400, minHeight: 460)
        #endif
    }
}

/// A read-only year calendar. Tapping a day that has names shows who is off.
struct ReadOnlyCalendar: View {
    let year: Int
    let days: [DayDate: CalendarDay]
    let marked: Set<DayDate>
    let markLabel: String
    @State private var namesDay: CalendarDay?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            month
            #endif
            CalendarLegend(markLabel: markLabel, showsBlocked: days.values.contains(where: \.blocked))
            #if os(macOS)
            month
            #endif
        }
        .sheet(item: $namesDay) { day in
            WhoIsOffSheet(day: day)
        }
    }

    private var month: some View {
        MonthCalendar(year: year, days: days, marked: marked) { namesDay = $0 }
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
