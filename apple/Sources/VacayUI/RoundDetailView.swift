import SwiftUI
import VacayKit

struct RoundDetailView: View {
    let title: String
    @State private var model: RoundDetailViewModel
    @State private var returningBid: Bid?
    @State private var confirmingSkip = false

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
                if model.isManager, model.round != nil {
                    managerPanel
                }
                if model.canBid, let round = model.round {
                    bidPanel(year: round.year)
                }
                queueSection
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
        .sheet(item: $returningBid) { bid in
            ReturnBidSheet(bid: bid, staffName: model.pendingEntry?.staff.name ?? "") { note in
                await model.returnBid(bid, note: note)
                return model.errorMessage == nil
            }
        }
        .confirmationDialog("Skip \(model.currentEntry?.staff.name ?? "current person")?",
                            isPresented: $confirmingSkip, titleVisibility: .visible) {
            Button("Skip", role: .destructive) { Task { await model.skipCurrent() } }
        } message: {
            Text("The next person in seniority order will be up.")
        }
    }

    // MARK: Manager

    @ViewBuilder private var managerPanel: some View {
        GroupBox("Manager") {
            VStack(alignment: .leading, spacing: 12) {
                if model.canOpen {
                    Text("This round is a draft. Opening it puts the most senior person up.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button {
                        Task { await model.openRound() }
                    } label: { Label("Open round", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking)
                }

                if let pending = model.pendingEntry, let bid = pending.bid {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(pending.staff.name) requested \(bid.dates.count) day\(bid.dates.count == 1 ? "" : "s")")
                            .font(.headline)
                        Text(DateText.summary(bid.dates))
                            .font(.callout)
                        if let submitted = bid.submittedAt {
                            Text("Submitted \(submitted)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Button {
                            Task { await model.approve(bid) }
                        } label: { Label("Approve", systemImage: "checkmark") }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        Button {
                            returningBid = bid
                        } label: { Label("Return…", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.bordered)
                    }
                    .disabled(model.isWorking)
                } else if model.round?.status == .open {
                    Text(model.currentEntry.map { "Waiting on \($0.staff.name) to bid." } ?? "No one is up.")
                        .font(.callout).foregroundStyle(.secondary)
                }

                if model.canSkip {
                    Button(role: .destructive) {
                        confirmingSkip = true
                    } label: {
                        Label("Skip \(model.currentEntry?.staff.name ?? "current person")", systemImage: "forward.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isWorking)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Bidding

    private func bidPanel(year: Int) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Pick your days")
                        .font(.headline)
                    Spacer()
                    Text(model.counterText)
                        .monospacedDigit()
                        .font(.headline)
                        .foregroundStyle(model.selection.count == model.allotment ? Color.green : .primary)
                }
                CalendarLegend()
                YearCalendarView(year: year, model: model)
                HStack {
                    Button("Clear") { model.clearSelection() }
                        .disabled(model.selection.isEmpty || model.isWorking)
                    Spacer()
                    Button {
                        Task { await model.submit() }
                    } label: {
                        if model.isWorking { ProgressView().controlSize(.small) } else { Text("Submit") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canSubmit)
                }
            }
        }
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
                QueueRow(position: index + 1, entry: entry, isMe: entry.staff.id == model.me.id)
                    .padding(.vertical, 4)
                Divider()
            }
        }
    }
}

struct ReturnBidSheet: View {
    let bid: Bid
    let staffName: String
    /// Returns true on success so the sheet can close.
    let onReturn: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(DateText.summary(bid.dates))
                } header: {
                    Text("Return \(staffName.isEmpty ? "this" : staffName + "'s") bid")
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
