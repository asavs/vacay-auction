import SwiftUI
import VacayKit

/// App root shared by iOS and macOS: "who are you?" picker until a staff member is chosen,
/// then the team’s bidding year.
public struct RootView: View {
    @State private var session: SessionStore

    public init(session: SessionStore? = nil) {
        _session = State(initialValue: session ?? SessionStore())
    }

    public var body: some View {
        Group {
            if let user = session.currentUser {
                NavigationStack {
                    YearHomeView(session: session, me: user)
                }
                // New identity → fresh view models.
                .id(user.id)
            } else {
                NavigationStack {
                    StaffPickerView(session: session)
                }
            }
        }
        .task {
            if session.staffList.isEmpty { await session.loadStaff() }
        }
    }
}

// MARK: - Who are you?

struct StaffPickerView: View {
    @Bindable var session: SessionStore
    @State private var serverURL = ""

    var body: some View {
        List {
            Section {
                if session.staffList.isEmpty && !session.isLoading {
                    Text("No staff loaded yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(session.staffList) { staff in
                    Button {
                        session.select(staff)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(staff.name).font(.headline)
                                Text("Seniority #\(staff.seniorityRank) · \(staff.allotmentDays) days")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if staff.isManager {
                                Text("Manager")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Who are you?")
            } footer: {
                Text("Prototype sign-in: pick your name. You can switch user later.")
            }

            if let error = session.errorMessage {
                Section { ErrorText(message: error) }
            }

            Section("Server") {
                TextField("http://localhost:8080", text: $serverURL)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .onSubmit(applyServer)
                Button("Connect", action: applyServer)
            }
        }
        .navigationTitle("Vacation Bidding")
        .refreshable { await session.loadStaff() }
        .overlay { if session.isLoading { ProgressView() } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await session.loadStaff() }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
        .onAppear { serverURL = session.baseURLString }
    }

    private func applyServer() {
        session.setBaseURL(serverURL)
        Task { await session.loadStaff() }
    }
}
