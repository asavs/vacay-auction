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
    @State private var serverExpanded = false
    @State private var pendingPasscode: Staff?
    @State private var passcodeInput = ""
    @State private var passcodeError: String?
    @State private var signingIn = false
    @State private var showingJoin = false

    var body: some View {
        List {
            Section {
                LakeArtwork(baseURL: session.baseURL)
                    .aspectRatio(1.5, contentMode: .fit)
                    .frame(maxHeight: 280)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                if session.staffList.isEmpty && !session.isLoading && session.errorMessage == nil {
                    Text("No profiles available.")
                        .foregroundStyle(.secondary)
                }
                ForEach(session.staffList) { staff in
                    Button {
                        Task { await attemptSignIn(staff) }
                    } label: {
                        HStack {
                            Image(systemName: staff.isManager ? "person.2.circle.fill" : "person.crop.circle")
                                .font(.title2)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(staff.name).font(.headline)
                                if !staff.isManager {
                                    Text("Rank \(staff.seniorityRank)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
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
                    .disabled(signingIn)
                }
                Button {
                    showingJoin = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text("Add my name").font(.headline)
                            Text("Your manager approves new people")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                Text("Choose your profile")
            }

            if let error = session.errorMessage {
                Section { ErrorText(message: error) }
            }

            Section {
                DisclosureGroup("Server connection", isExpanded: $serverExpanded) {
                    TextField("http://localhost:18427", text: $serverURL)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .onSubmit(applyServer)
                    Button("Connect", action: applyServer)
                }
            }
        }
        .navigationTitle("Vacation Bidding")
        .refreshable { await session.loadStaff() }
        .overlay { if session.isLoading || signingIn { ProgressView() } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await session.loadStaff() }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
        .onAppear { serverURL = session.baseURLString }
        .sheet(item: $pendingPasscode) { staff in
            PasscodeSheet(staffName: staff.name, passcode: $passcodeInput, error: passcodeError, isBusy: signingIn) {
                Task { await attemptSignIn(staff, passcode: passcodeInput) }
            } onCancel: {
                pendingPasscode = nil
                passcodeInput = ""
                passcodeError = nil
            }
        }
        .sheet(isPresented: $showingJoin) {
            JoinSheet(baseURL: session.baseURL)
        }
    }

    /// Signs in; if the manager set a passcode the server asks for one first.
    private func attemptSignIn(_ staff: Staff, passcode: String? = nil) async {
        signingIn = true
        defer { signingIn = false }
        do {
            try await session.signIn(staff, passcode: passcode)
            pendingPasscode = nil
            passcodeInput = ""
            passcodeError = nil
        } catch let error as APIError where error.isPasscodeRequired {
            if passcode == nil {
                pendingPasscode = staff
            } else {
                passcodeError = "That passcode didn’t match. Try again."
            }
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

    private func applyServer() {
        session.setBaseURL(serverURL)
        Task { await session.loadStaff() }
    }
}

// MARK: - Manager passcode

struct PasscodeSheet: View {
    let staffName: String
    @Binding var passcode: String
    let error: String?
    let isBusy: Bool
    let onSubmit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Manager access needs the passcode.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    SecureField("Passcode", text: $passcode)
                        .onSubmit(onSubmit)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                if let error {
                    Section { ErrorText(message: error) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Manager passcode")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sign in", action: onSubmit)
                        .disabled(isBusy || passcode.isEmpty)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 240)
    }
}

// MARK: - Add my name

struct JoinSheet: View {
    let baseURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var sentName: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Email (optional)", text: $email)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        #endif
                }
                if let errorMessage {
                    Section { ErrorText(message: errorMessage) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add my name")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        Task { await send() }
                    }
                    .disabled(isSending || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .alert("Request sent", isPresented: Binding(get: { sentName != nil }, set: { if !$0 { dismiss() } })) {
                Button("Done") { dismiss() }
            } message: {
                Text("Sent. \(sentName ?? "You") will appear once the manager approves.")
            }
        }
        .frame(minWidth: 380, minHeight: 280)
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            let request = try await APIClient(baseURL: baseURL).send(API.join(NewJoin(
                name: name.trimmingCharacters(in: .whitespaces),
                email: email.trimmingCharacters(in: .whitespaces))))
            sentName = request.name
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
