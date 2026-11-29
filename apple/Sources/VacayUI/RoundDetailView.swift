import SwiftUI
import VacayKit

struct RoundDetailView: View {
    let title: String
    @State private var model: RoundDetailViewModel
    @State private var returning: Review?
    @State private var confirmingSkip = false
    @State private var confirmingOpen = false
    @State private var editingSettings = false

    init(roundId: Int, title: String, me: Staff, client: APIClient) {
        self.title = title
        _model = State(initialValue: RoundDetailViewModel(roundId: roundId, me: me, client: client))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let error = model.errorMessage {
                    ErrorText(message: error)
                }
                if let banner = model.banner {
                    BannerView(banner: banner)
                }
                if let manager = model.manager {
                    managerPanel(manager)
                }
                if model.canBid, let round = model.round {
                    bidPanel(year: round.year)
                }
                if let viewer = model.detail?.viewer, let bidId = viewer.pendingBidId {
                    pendingPanel(bidId: bidId, ranges: viewer.pendingRanges)
                }
                if let ranges = model.detail?.viewer.approvedRanges, !ranges.isEmpty {
                    GroupBox("Your approved days") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(ranges, id: \.self) { Text($0).font(.callout) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                queueSection
                if let round = model.round, !round.rules.isEmpty {
                    rulesPanel(round.rules)
                }
                // Not while picking days: the picker already shows the same calendar.
                if let detail = model.detail, !model.canBid, detail.round.status != .draft {
                    GroupBox {
                        ReadOnlyCalendar(title: "Unit calendar", year: detail.round.year,
                                         days: model.calendarIndex,
                                         marked: Set(detail.viewer.approvedDates), markLabel: "Your days")
                    }
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(model.round?.name ?? title)
        .overlay { if model.detail == nil && model.isLoading { ProgressView() } }
        .refreshable { await model.load() }
        .task { await model.load() }
        .task { await model.poll(every: .seconds(10)) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.load() }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .disabled(model.isLoading)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.canBid { submitBar }
        }
        .sheet(item: $returning) { review in
            ReturnBidSheet(review: review) { note in
                await model.returnBid(bidId: review.bidId, note: note)
                return model.errorMessage == nil
            }
        }
        .sheet(isPresented: $editingSettings) {
            if let round = model.round {
                RoundSettingsSheet(title: "Edit settings", saveLabel: "Save", form: RoundSettingsForm(round: round)) { form in
                    try await model.updateSettings(form.update)
                }
            }
        }
        .confirmationDialog("Skip \(model.manager?.skipStaffName ?? "current person")?",
                            isPresented: $confirmingSkip, titleVisibility: .visible) {
            Button("Skip", role: .destructive) { Task { await model.skipCurrent() } }
        } message: {
            Text("The next person in seniority order will be up. They can still bid later on the days that are left.")
        }
        .confirmationDialog("Open this round for bidding?", isPresented: $confirmingOpen, titleVisibility: .visible) {
            Button("Open round") { Task { await model.openRound() } }
        } message: {
            Text("The most senior person will be up first. An open round can't be moved back to draft.")
        }
    }

    // MARK: Manager

    private func managerPanel(_ manager: ManagerPanel) -> some View {
        GroupBox("Manager") {
            VStack(alignment: .leading, spacing: 12) {
                if let message = manager.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                if manager.canOpen || model.round?.status == .draft {
                    HStack {
                        if manager.canOpen {
                            Button {
                                confirmingOpen = true
                            } label: { Label("Open round", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                        }
                        if model.round?.status == .draft {
                            Button {
                                editingSettings = true
                            } label: { Label("Edit settings", systemImage: "slider.horizontal.3") }
                            .buttonStyle(.bordered)
                        }
                    }
                    .disabled(model.isWorking)
                }
                ForEach(Array(manager.reviews.enumerated()), id: \.element.id) { index, review in
                    if index > 0 { Divider() }
                    reviewView(review)
                }
                // One calendar for every waiting bid, so overlaps between them show.
                if !manager.reviews.isEmpty, let year = model.round?.year {
                    ReadOnlyCalendar(title: "Show on the calendar", year: year, days: model.calendarIndex,
                                     marked: Set(manager.reviews.flatMap(\.dates)), markLabel: "Requested")
                }
                if let name = manager.skipStaffName {
                    Button(role: .destructive) {
                        confirmingSkip = true
                    } label: {
                        Label("Skip \(name)", systemImage: "forward.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isWorking)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func reviewView(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(review.title).font(.headline)
                ForEach(review.dateRanges, id: \.self) { range in
                    Text(range).font(.callout)
                }
            }
            HStack {
                Button {
                    Task { await model.approve(bidId: review.bidId) }
                } label: { Label("Approve", systemImage: "checkmark") }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                Button {
                    returning = review
                } label: { Label("Return…", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
            }
            .disabled(model.isWorking)
        }
    }

    // MARK: Rules

    private func rulesPanel(_ rules: [String]) -> some View {
        GroupBox("Rules") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rules, id: \.self) { rule in
                    Label {
                        Text(rule).font(.callout)
                    } icon: {
                        Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Bidding

    private func bidPanel(year: Int) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pick your days").font(.headline)
                CalendarLegend(showsBlocked: model.hasBlockedDays)
                YearCalendarView(year: year, model: model)
            }
        }
    }

    /// Shown while a bid awaits approval: what was asked for, and a way to take it back.
    private func pendingPanel(bidId: Int, ranges: [String]) -> some View {
        GroupBox("Your requested days") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ranges, id: \.self) { Text($0).font(.callout) }
                Text("You can take this back and change your days until your manager decides.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    Task { await model.withdraw(bidId: bidId) }
                } label: { Label("Withdraw bid", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
                .disabled(model.isWorking)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Pinned to the bottom while bidding, so Submit is always reachable.
    private var submitBar: some View {
        HStack {
            Text(model.counterText)
                .monospacedDigit()
                .font(.headline)
                .foregroundStyle(model.selection.count == model.allotment ? Color.green : .primary)
            Spacer()
            Button("Clear") { model.clearSelection() }
                .buttonStyle(.bordered)
                .disabled(model.selection.isEmpty || model.isWorking)
            // No "are you sure": a submitted bid can be withdrawn until the manager decides.
            Button {
                Task { await model.submit() }
            } label: {
                if model.isWorking { ProgressView().controlSize(.small) } else { Text("Submit") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canSubmit)
        }
        .padding()
        .background(.bar)
    }

    // MARK: Queue

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Queue").font(.title3.bold())
            if model.queue.isEmpty {
                Text(model.detail == nil ? "Loading…" : "No one in the queue.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(model.queue.enumerated()), id: \.element.id) { index, entry in
                QueueRow(position: index + 1, entry: entry)
                    .padding(.vertical, 4)
                Divider()
            }
        }
    }
}

struct ReturnBidSheet: View {
    let review: Review
    /// Returns true on success so the sheet can close.
    let onReturn: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(review.dateRanges, id: \.self) { Text($0) }
                } header: {
                    Text("Return \(review.staffName)'s bid")
                }
                Section("Note") {
                    TextField("e.g. Christmas week is already full", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Return bid")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Return") {
                        Task {
                            isSaving = true
                            let ok = await onReturn(note.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSaving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(isSaving || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 280)
    }
}
