import SwiftUI
import VacayKit

struct YearHomeView: View {
    let session: SessionStore
    let me: Staff
    @State private var home: YearHome?
    @State private var selectedID: Int?
    @State private var showingCreate = false
    @State private var showingStaff = false
    @State private var errorMessage: String?

    private var selected: VacationYear? {
        guard let home else { return nil }
        return home.years.first { $0.id == selectedID } ?? home.years.first { $0.id == home.homeId }
    }

    var body: some View {
        Group {
            if let year = selected {
                RoundDetailView(roundId: year.id, title: String(year.year), me: me, client: session.client)
                    .id(year.id)
            } else if let errorMessage {
                VStack {
                    ErrorText(message: errorMessage)
                    Button("Try again") { Task { await load() } }
                }
            } else if let home {
                ContentUnavailableView {
                    Label(me.isManager ? "No vacation years yet" : "Bidding hasn’t opened", systemImage: "calendar")
                } actions: {
                    if home.nextYear != nil {
                        Button("Add vacation year") { showingCreate = true }.buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ProgressView("Loading vacation year…")
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Menu {
                    if home?.nextYear != nil {
                        Button("Add vacation year", systemImage: "plus") { showingCreate = true }
                    }
                    if me.isManager {
                        Button("Staff directory", systemImage: "person.2") { showingStaff = true }
                    }
                    Button("Switch profile", systemImage: "person.crop.circle") { session.switchUser() }
                } label: {
                    Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                }
                if let home, home.years.count > 1, let selected {
                    Menu {
                        Picker("Vacation year", selection: Binding(get: { selected.id }, set: { selectedID = $0 })) {
                            ForEach(home.years) { Text(String($0.year)).tag($0.id) }
                        }
                    } label: {
                        Text(String(selected.year)).monospacedDigit()
                    }
                    .accessibilityLabel("Vacation year, " + String(selected.year))
                }
            }
        }
        .navigationDestination(isPresented: $showingStaff) { StaffAdminView(client: session.client) }
        .task {
            await load()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await load()
            }
        }
        .sheet(isPresented: $showingCreate) {
            if let next = home?.nextYear {
                RoundSettingsSheet(title: "Add vacation year", saveLabel: "Create", form: RoundSettingsForm(year: next)) { form in
                    let saved = try await session.client.send(API.createRound(form.newRound))
                    selectedID = saved.id
                    await load()
                }
            }
        }
    }

    private func load() async {
        do {
            let data = try await session.client.send(API.yearHome())
            guard !Task.isCancelled else { return }
            home = data
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
