import SwiftUI
import VacayKit

/// New round, and a draft round's "Edit settings". Same form for both.
struct RoundSettingsSheet: View {
    let title: String
    let saveLabel: String
    /// Throws to keep the sheet open and show the server's message.
    let onSave: (RoundSettingsForm) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var form: RoundSettingsForm
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var addingDates = false

    init(title: String, saveLabel: String, form: RoundSettingsForm,
         onSave: @escaping (RoundSettingsForm) async throws -> Void) {
        self.title = title
        self.saveLabel = saveLabel
        self.onSave = onSave
        _form = State(initialValue: form)
    }

    var body: some View {
        NavigationStack {
            Form {
                // At the top, so a server error after Save is seen without scrolling.
                if let errorMessage {
                    Section { ErrorText(message: errorMessage) }
                }
                Section {
                    TextField("Name (optional)", text: $form.name, prompt: Text("\(String(form.year)) vacation bid"))
                    Stepper("Year: \(String(form.year))", value: $form.year, in: 1900...9999)
                    Stepper("People off per day: \(form.maxOffPerDay)", value: $form.maxOffPerDay, in: 1...50)
                }
                Section("Approval") {
                    Picker("Approval", selection: $form.approval) {
                        Text("Manager reviews each bid").tag(Approval.manager)
                        Text("Approve automatically").tag(Approval.auto)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("Time limit") {
                    Toggle("Limit each turn", isOn: $form.limitTurns)
                    if form.limitTurns {
                        LabeledContent("Hours per turn") {
                            HStack {
                                TextField("Hours", value: $form.turnHours, format: .number)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 64)
                                    #if os(iOS)
                                    .keyboardType(.numberPad)
                                    #endif
                                Stepper("Hours per turn", value: $form.turnHours, in: 1...720)
                                    .labelsHidden()
                            }
                        }
                    }
                }
                Section("Calendar privacy") {
                    Toggle("Show names to staff", isOn: $form.showNames)
                }
                Section("Date-specific limits") {
                    ForEach(Array(form.exceptions.enumerated()), id: \.offset) { index, limit in
                        DayLimitRow(limit: limit) { form.exceptions.remove(at: index) }
                    }
                    .onDelete { form.exceptions.remove(atOffsets: $0) }
                    Button {
                        addingDates = true
                    } label: { Label("Set a date-specific limit", systemImage: "plus") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveLabel) {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            do {
                                try await onSave(form)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }
                    .disabled(isSaving || form.turnHours < 1)
                }
            }
            .sheet(isPresented: $addingDates) {
                AddDayLimitSheet(year: form.year) { form.addException($0) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 560)
        #endif
    }
}

/// One range in "Different limits": its dates and optional label, then how many may be off.
private struct DayLimitRow: View {
    let limit: DayLimit
    let onRemove: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(DateText.span(limit.startDate, limit.endDate))
                Text(PeopleOff.rule(limit))
                    .font(.caption)
                    .foregroundStyle(limit.maxOff == 0 ? Color.red : .secondary)
            }
            Spacer()
            Button(role: .destructive, action: onRemove) {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .accessibilityLabel("Remove")
        }
    }
}

enum PeopleOff {
    /// The row's second line, worded like the server's rules: "Nobody off (Christmas)",
    /// "1 person off", "Up to 2 people off".
    static func rule(_ limit: DayLimit) -> String {
        let who = switch limit.maxOff {
        case 0: "Nobody off"
        case 1: "1 person off"
        default: "Up to \(limit.maxOff) people off"
        }
        guard let label = limit.label, !label.isEmpty else { return who }
        return "\(who) (\(label))"
    }
}

/// "Add dates": a run of days with its own limit.
private struct AddDayLimitSheet: View {
    let year: Int
    let onAdd: (DayLimit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var from: Date
    @State private var to: Date
    @State private var maxOff = 0
    @State private var label = ""

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    init(year: Int, onAdd: @escaping (DayLimit) -> Void) {
        self.year = year
        self.onAdd = onAdd
        let start = Self.date(DayDate(year: year, month: 1, day: 1)!)
        _from = State(initialValue: start)
        _to = State(initialValue: start)
    }

    private var yearRange: ClosedRange<Date> {
        Self.date(DayDate(year: year, month: 1, day: 1)!)...Self.date(DayDate(year: year, month: 12, day: 31)!)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("From", selection: $from, in: yearRange, displayedComponents: .date)
                    DatePicker("To", selection: $to, in: from...yearRange.upperBound, displayedComponents: .date)
                }
                Section {
                    Picker("People off", selection: $maxOff) {
                        Text("Nobody").tag(0)
                        ForEach(1...20, id: \.self) { Text("\($0)").tag($0) }
                    }
                    TextField("Label", text: $label, prompt: Text("Optional"))
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add dates")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .onChange(of: from) { _, newValue in
                if to < newValue { to = newValue }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        onAdd(DayLimit(startDate: Self.day(from), endDate: Self.day(max(from, to)),
                                       maxOff: maxOff, label: trimmed.isEmpty ? nil : trimmed))
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 320)
    }

    private static func date(_ day: DayDate) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))!
    }

    private static func day(_ date: Date) -> DayDate {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return DayDate(year: c.year!, month: c.month!, day: c.day!)!
    }
}
