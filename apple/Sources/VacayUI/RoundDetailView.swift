import SwiftUI
import VacayKit

private enum RoundPanel: String, Identifiable {
    case rules = "Round rules"
    case calendar = "Team calendar"
    var id: Self { self }
}

struct RoundDetailView: View {
    let title: String
    @State private var model: RoundDetailViewModel
    @State private var returning: Review?
    @State private var confirmingSkip = false
    @State private var confirmingOpen = false
    @State private var prompted = false
    @State private var rulesReceiptDue = false
    @State private var panel: RoundPanel?
    @State private var editingSettings = false

    init(roundId: Int, title: String, me: Staff, client: APIClient) {
        self.title = title
        _model = State(initialValue: RoundDetailViewModel(roundId: roundId, me: me, client: client))
    }

    private var approvalBanner: Banner? {
        guard let detail = model.detail, !detail.viewer.approvedRanges.isEmpty,
              detail.viewer.banner?.kind == "approved" else { return nil }
        return detail.viewer.banner
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let error = model.errorMessage {
                    ErrorText(message: error)
                }
                if let detail = model.detail {
                    roundPrint(detail)
                }
                if let banner = model.banner, !model.canBid, approvalBanner == nil {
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
                if let viewer = model.detail?.viewer, !viewer.approvedRanges.isEmpty {
                    let copy = approvalBanner
                    let legacy = copy == nil || copy?.title == "Your vacation is approved"
                    let singleDate = viewer.approvedDates.count == 1 ? viewer.approvedDates.first : nil
                    let fallback = singleDate.map { "You’re off " + DateText.long($0) + "." } ?? "Your days off"
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label {
                                    Text(legacy ? fallback : copy?.title ?? fallback).font(.headline)
                                } icon: {
                                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                }
                                Spacer()
                                Button { panel = .calendar } label: {
                                    Label("Team calendar", systemImage: "calendar").labelStyle(.iconOnly)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .help("Team calendar")
                            }
                            if legacy ? singleDate == nil : copy?.body != nil {
                                Text(legacy ? viewer.approvedRanges.joined(separator: "\n") : copy?.body ?? "")
                                    .font(.system(.title2, design: .serif))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                queueSection
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .navigationTitle(model.detail == nil ? title : "")
        .navigationBarTitleDisplayMode(.inline)
        #else
        .navigationTitle(model.round?.name ?? title)
        #endif
        .overlay { if model.detail == nil && model.isLoading { ProgressView() } }
        .refreshable { await model.load() }
        .task { await model.load() }
        .task { await model.poll(every: .seconds(10)) }
        .onChange(of: model.detail?.viewer.showRulesOnEntry, initial: true) { _, shouldShow in
            if shouldShow == true && !prompted {
                prompted = true
                panel = .rules
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.canBid { submitBar }
        }
        .sheet(item: $panel, onDismiss: saveRulesReceipt) { selected in
            if let detail = model.detail {
                switch selected {
                case .rules:
                    NavigationStack {
                        List(detail.round.rules, id: \.self) { Text($0) }
                            .onAppear { rulesReceiptDue = detail.viewer.showRulesOnEntry }
                            .navigationTitle(selected.rawValue)
                            #if os(iOS)
                            .navigationBarTitleDisplayMode(.inline)
                            #endif
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { panel = nil }
                                }
                            }
                    }
                    #if os(macOS)
                    .frame(minWidth: 400, minHeight: 460)
                    #endif
                case .calendar:
                    let requested = model.manager?.reviews.flatMap(\.dates) ?? []
                    TeamCalendarSheet(calendar: ReadOnlyCalendar(
                        year: detail.round.year, days: model.calendarIndex,
                        marked: Set(requested.isEmpty ? detail.viewer.approvedDates : requested),
                        markLabel: requested.isEmpty ? "Your days" : "Requested"
                    ))
                }
            }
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
            Text("This ends their turn. They can still bid on available dates later.")
        }
        .confirmationDialog("Open bidding?", isPresented: $confirmingOpen, titleVisibility: .visible) {
            Button("Open bidding") { Task { await model.openRound() } }
        } message: {
            Text("The first person’s turn starts now. Year settings will be locked.")
        }
    }

    private func saveRulesReceipt() {
        guard rulesReceiptDue else { return }
        rulesReceiptDue = false
        Task {
            do { _ = try await model.client.send(API.markRulesSeen(model.roundId)) }
            catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func roundPrint(_ detail: RoundDetail) -> some View {
        let pine = Color(red: 0.08, green: 0.23, blue: 0.21)
        let paper = Color(red: 1, green: 0.96, blue: 0.86)
        let status = detail.turnLabel ?? detail.round.statusLabel
        return VStack(alignment: .leading, spacing: 8) {
            Text(status.uppercased())
                .font(.caption2.bold()).tracking(1.4)
            Text(detail.round.name)
                .font(.system(.largeTitle, design: .serif).weight(.medium))
                .accessibilityAddTraits(.isHeader)
                .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                    max(0, min(width * 0.61, 430) - 40)
                }
        }
        .foregroundStyle(paper)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 158, alignment: .bottomLeading)
        .background {
            GeometryReader { geo in
                ZStack(alignment: .trailing) {
                    pine
                    LakeArtwork(baseURL: model.client.baseURL)
                        .frame(width: geo.size.width * 0.85)
                    LinearGradient(stops: [
                        .init(color: pine, location: 0.06),
                        .init(color: pine.opacity(0.96), location: 0.18),
                        .init(color: pine.opacity(0.83), location: 0.38),
                        .init(color: .clear, location: 0.78)
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Manager

    private func managerPanel(_ manager: ManagerPanel) -> some View {
        GroupBox(manager.heading) {
            VStack(alignment: .leading, spacing: 12) {
                if let message = manager.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                if manager.canOpen || model.round?.status == .draft {
                    HStack {
                        if manager.canOpen {
                            Button {
                                confirmingOpen = true
                            } label: { Label("Open bidding", systemImage: "play.fill") }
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
                Button("Round rules") { panel = .rules }
                if model.round?.status != .draft {
                    Button { panel = .calendar } label: {
                        Label(manager.reviews.isEmpty ? "Team calendar" : "View requested dates", systemImage: "calendar")
                    }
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
                } label: { Label("Request changes", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
            }
            .disabled(model.isWorking)
        }
    }

    // MARK: Bidding

    private func bidPanel(year: Int) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.banner?.title ?? "Choose your dates").font(.headline)
                    Spacer()
                    Button("Round rules") { panel = .rules }
                }
                if let guidance = model.banner?.body {
                    Text(guidance).font(.subheadline).foregroundStyle(.secondary)
                }
                CalendarLegend(showsBlocked: model.hasBlockedDays)
                MonthCalendar(year: year, model: model)
            }
        }
    }

    /// Shown while a bid awaits approval: what was asked for, and a way to take it back.
    private func pendingPanel(bidId: Int, ranges: [String]) -> some View {
        GroupBox("Your requested days") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ranges, id: \.self) { Text($0).font(.callout) }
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
                if model.isWorking { ProgressView().controlSize(.small) } else { Text(model.detail?.viewer.submitLabel ?? "Submit bid") }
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
            Text("Bidding order").font(.title3.bold())
            if model.queue.isEmpty {
                Text(model.detail == nil ? "Loading…" : "No staff in the bidding order.")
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
                    Text(review.staffName)
                }
                Section("What needs to change?") {
                    TextField("Note", text: $note, prompt: Text(""), axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Request changes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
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
