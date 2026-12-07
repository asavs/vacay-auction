import SwiftUI
import VacayKit

struct StaffAdminView: View {
    @State private var model: StaffAdminViewModel
    @State private var showingAdd = false
    @State private var editing: Staff?

    init(client: APIClient) {
        _model = State(initialValue: StaffAdminViewModel(client: client))
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Section { ErrorText(message: error) }
            }
            if !model.joinRequests.isEmpty {
                Section("Waiting for you") {
                    ForEach(model.joinRequests) { request in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(request.name).font(.headline)
                                Text(request.email.isEmpty ? "Asked to join" : request.email)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Approve") {
                                Task { _ = await model.approve(request) }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Decline", role: .destructive) {
                                Task { await model.reject(request) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            Section {
                ForEach(model.staff) { staff in
                    Button {
                        editing = staff
                    } label: {
                        HStack {
                            if !staff.isManager {
                                Text("\(staff.seniorityRank).")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 32, alignment: .trailing)
                            }
                            VStack(alignment: .leading) {
                                Text(staff.name)
                                Text(staff.email).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if staff.isManager {
                                Text("Manager").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text(staff.allotmentDays == 1 ? "1 day" : "\(staff.allotmentDays) days")
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Staff directory")
        .refreshable { await model.load() }
        .task { await model.load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.load() }
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAdd = true
                } label: { Label("Add staff", systemImage: "person.badge.plus") }
            }
        }
        .sheet(isPresented: $showingAdd) {
            AddStaffSheet(model: model)
        }
        .sheet(item: $editing) { person in
            EditStaffSheet(person: person, model: model)
        }
    }
}

// MARK: - Edit person

struct EditStaffSheet: View {
    let person: Staff
    let model: StaffAdminViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var email: String
    @State private var rank: Int
    @State private var allotment: Int
    @State private var role: Role
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var confirmingRemove = false

    init(person: Staff, model: StaffAdminViewModel) {
        self.person = person
        self.model = model
        _name = State(initialValue: person.name)
        _email = State(initialValue: person.email)
        _rank = State(initialValue: person.seniorityRank)
        _allotment = State(initialValue: person.allotmentDays)
        _role = State(initialValue: person.role)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Email", text: $email)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                Stepper("Seniority rank: \(rank)", value: $rank, in: 1...999)
                Stepper("Vacation days: \(allotment)", value: $allotment, in: 0...365)
                Picker("Role", selection: $role) {
                    Text("Staff").tag(Role.staff)
                    Text("Manager").tag(Role.manager)
                }
                if let errorMessage {
                    ErrorText(message: errorMessage)
                }
                Section {
                    Button("Remove from the list", role: .destructive) {
                        confirmingRemove = true
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit person")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Remove \(person.name)?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    Task { await remove() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They come off the list and can’t sign in any more. Their name stays in the activity log.")
            }
        }
        .frame(minWidth: 400, minHeight: 360)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await model.update(person.id, StaffUpdate(
                name: name.trimmingCharacters(in: .whitespaces),
                email: email.trimmingCharacters(in: .whitespaces),
                seniorityRank: rank, allotmentDays: allotment, role: role))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await model.remove(person.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Add staff

struct AddStaffSheet: View {
    let model: StaffAdminViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var rank = 1
    @State private var allotment = 10
    @State private var role: Role = .staff
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Email", text: $email)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                Stepper("Seniority rank: \(rank)", value: $rank, in: 1...999)
                Stepper("Vacation days: \(allotment)", value: $allotment, in: 0...365)
                Picker("Role", selection: $role) {
                    Text("Staff").tag(Role.staff)
                    Text("Manager").tag(Role.manager)
                }
                if let error = model.errorMessage {
                    ErrorText(message: error)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add staff")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            let created = await model.add(NewStaff(
                                name: name.trimmingCharacters(in: .whitespaces),
                                email: email.trimmingCharacters(in: .whitespaces),
                                seniorityRank: rank, allotmentDays: allotment, role: role))
                            isSaving = false
                            if created != nil { dismiss() }
                        }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 320)
        .onAppear { rank = model.nextSeniorityRank }
    }
}
