import SwiftUI
import VacayKit

struct StaffAdminView: View {
    @State private var model: StaffAdminViewModel
    @State private var showingAdd = false

    init(client: APIClient) {
        _model = State(initialValue: StaffAdminViewModel(client: client))
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Section { ErrorText(message: error) }
            }
            Section {
                ForEach(model.staff) { staff in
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
    }
}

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
