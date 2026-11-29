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
                                Text("\(String(round.year)) · max \(round.maxOffPerDay) off per day")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(round.status.rawValue.capitalized)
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
            CreateRoundSheet(model: model)
        }
    }
}

struct StaffRoute: Hashable {}

struct CreateRoundSheet: View {
    let model: RoundsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var year = Calendar(identifier: .gregorian).component(.year, from: .now) + 1
    @State private var maxOff = 2
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name, prompt: Text("\(String(year)) vacation bid"))
                Stepper("Year: \(String(year))", value: $year, in: 2000...2100)
                Stepper("Max off per day: \(maxOff)", value: $maxOff, in: 1...50)
                if let error = model.errorMessage {
                    ErrorText(message: error)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New round")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isSaving = true
                            let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty
                                ? "\(year) vacation bid" : name
                            let created = await model.create(NewRound(name: finalName, year: year, maxOffPerDay: maxOff))
                            isSaving = false
                            if created != nil { dismiss() }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .frame(minWidth: 360, minHeight: 260)
    }
}
