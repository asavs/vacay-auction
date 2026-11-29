import SwiftUI
import VacayKit

struct RoundsListView: View {
    let session: SessionStore
    let me: Staff
    @State private var model: RoundsViewModel
    @State private var showingCreate = false

    init(session: SessionStore, me: Staff) {
        self.session = session
        self.me = me
        _model = State(initialValue: RoundsViewModel(client: session.client))
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Section { ErrorText(message: error) }
            }
            Section("Rounds") {
                if model.rounds.isEmpty && !model.isLoading {
                    Text(me.isManager ? "No rounds yet. Create one to get started." : "No rounds yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.rounds) { round in
                    NavigationLink(value: round) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(round.name).font(.headline)
                                Text(round.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(round.statusLabel)
                                .font(.caption.bold())
                                .foregroundStyle(round.status == .open ? Color.accentColor : .secondary)
                        }
                    }
                }
            }
            if me.isManager {
                Section("Manage") {
                    NavigationLink(value: StaffRoute()) {
                        Label("Staff", systemImage: "person.2")
                    }
                }
            }
        }
        .navigationTitle("Hi, \(me.name)")
        .navigationDestination(for: Round.self) { round in
            RoundDetailView(roundId: round.id, title: round.name, me: me, client: session.client)
        }
        .navigationDestination(for: StaffRoute.self) { _ in
            StaffAdminView(client: session.client)
        }
        .refreshable { await model.load() }
        .task { await model.load() }
        .overlay { if model.isLoading && model.rounds.isEmpty { ProgressView() } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.load() }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
            if me.isManager {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreate = true
                    } label: { Label("New round", systemImage: "plus") }
                }
            }
            ToolbarItem(placement: .cancellationAction) {
                Button("Switch user") { session.switchUser() }
            }
        }
        .sheet(isPresented: $showingCreate) {
            RoundSettingsSheet(title: "New round", saveLabel: "Create",
                               form: RoundSettingsForm(year: Calendar(identifier: .gregorian).component(.year, from: .now) + 1)) { form in
                try await model.create(form.newRound)
            }
        }
    }
}

struct StaffRoute: Hashable {}

