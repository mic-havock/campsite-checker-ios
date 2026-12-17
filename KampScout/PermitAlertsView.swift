import KampScoutKit
import SwiftUI

/// Creates a wilderness permit watch for the permits in the Kamp Scout catalog.
struct PermitAlertsView: View {
    @Bindable var appModel: AppModel

    @State private var permits: [WildernessPermit] = []
    @State private var permitID = ""
    @State private var urlText = ""
    @State private var divisions: [PermitDivision] = []
    @State private var selectedDivisionIDs: Set<String> = []
    @State private var divisionQuery = ""
    @State private var startDate = Date()
    @State private var endDate = Date()
    @State private var includeGroupSize = false
    @State private var groupSize = 1
    @State private var isLoadingCatalog = false
    @State private var isLoadingDivisions = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var confirmation: String?

    private var selectedPermit: WildernessPermit? {
        permits.first { $0.id == permitID }
    }

    private var visibleDivisions: [PermitDivision] {
        let query = divisionQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            return divisions
        }
        return divisions.filter { $0.name.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isLoadingCatalog && permits.isEmpty {
                    Section {
                        ProgressView("Loading permits")
                    }
                } else if permits.isEmpty {
                    Section {
                        Text(errorMessage ?? "The permit catalog is empty.")
                            .foregroundStyle(.red)
                        Button("Try again") {
                            Task { await loadCatalog() }
                        }
                    }
                } else {
                    Section("Permit") {
                        Picker("Permit", selection: $permitID) {
                            Text("Choose a permit").tag("")
                            ForEach(permits) { permit in
                                Text(permit.name).tag(permit.id)
                            }
                        }
                        if let selectedPermit, !selectedPermit.summary.isEmpty {
                            Text(selectedPermit.summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let url = selectedPermit?.recreationURL {
                            Link("View on Recreation.gov", destination: url)
                        }
                        TextField("Or paste a Recreation.gov permit URL", text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button("Use URL") {
                            applyURL()
                        }
                        .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Section("Zones") {
                        if permitID.isEmpty {
                            Text("Choose a permit to load its camps and zones.")
                                .foregroundStyle(.secondary)
                        } else if isLoadingDivisions {
                            ProgressView("Loading zones")
                        } else if divisions.isEmpty {
                            Text("No zones came back for this permit.")
                                .foregroundStyle(.secondary)
                        } else {
                            TextField("Filter zones", text: $divisionQuery)
                            Button(allVisibleSelected ? "Clear visible" : "Select visible") {
                                toggleVisible()
                            }
                            ForEach(visibleDivisions) { division in
                                Toggle(isOn: divisionBinding(division.id)) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(division.name)
                                        if !division.summary.isEmpty {
                                            Text(division.summary)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section("Alert") {
                        TextField("Name", text: $appModel.alertName)
                        TextField("Email", text: $appModel.alertEmail)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.emailAddress)
                            .autocorrectionDisabled()
                        DatePicker("Start", selection: $startDate, displayedComponents: .date)
                        DatePicker("End", selection: $endDate, displayedComponents: .date)
                        Toggle("Group size", isOn: $includeGroupSize)
                        if includeGroupSize {
                            Stepper(value: $groupSize, in: 1 ... 20) {
                                Text("\(groupSize)")
                            }
                        }
                    }

                    if let errorMessage, !permits.isEmpty {
                        Section {
                            Text(errorMessage)
                                .foregroundStyle(.red)
                        }
                    }
                    if let confirmation {
                        Section {
                            Text(confirmation)
                                .foregroundStyle(KampColor.forest)
                        }
                    }

                    Section {
                        Button(isSaving ? "Saving" : "Create permit alert") {
                            Task { await createWatch() }
                        }
                        .disabled(isSaving || permitID.isEmpty || selectedDivisionIDs.isEmpty)
                    }
                }
            }
            .navigationTitle("Permits")
            .task { await loadCatalog() }
            .onChange(of: permitID) {
                selectedDivisionIDs = []
                divisionQuery = ""
                Task { await loadDivisions() }
            }
        }
    }

    private var allVisibleSelected: Bool {
        !visibleDivisions.isEmpty && visibleDivisions.allSatisfy { selectedDivisionIDs.contains($0.id) }
    }

    private func toggleVisible() {
        if allVisibleSelected {
            for division in visibleDivisions {
                selectedDivisionIDs.remove(division.id)
            }
        } else {
            for division in visibleDivisions {
                selectedDivisionIDs.insert(division.id)
            }
        }
    }

    private func divisionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { selectedDivisionIDs.contains(id) },
            set: { isOn in
                if isOn {
                    selectedDivisionIDs.insert(id)
                } else {
                    selectedDivisionIDs.remove(id)
                }
            }
        )
    }

    private func applyURL() {
        guard let parsed = FormSupport.permitID(from: urlText) else {
            errorMessage = "Could not find a permit id in that URL."
            return
        }
        guard permits.contains(where: { $0.id == parsed }) else {
            errorMessage = "That permit is not in the Kamp Scout catalog."
            return
        }
        permitID = parsed
        urlText = ""
        errorMessage = nil
    }

    private func loadCatalog() async {
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        isLoadingCatalog = true
        defer { isLoadingCatalog = false }
        do {
            permits = try await client.permitCatalog()
            errorMessage = nil
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadDivisions() async {
        guard !permitID.isEmpty, let client = appModel.client else {
            divisions = []
            return
        }
        isLoadingDivisions = true
        defer { isLoadingDivisions = false }
        do {
            divisions = try await client.permitDivisions(permitID: permitID)
        } catch let error as KampScoutError {
            divisions = []
            errorMessage = error.userMessage
        } catch {
            divisions = []
            errorMessage = error.localizedDescription
        }
    }

    private func createWatch() async {
        let name = appModel.alertName.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = appModel.alertEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "Enter your name."
            return
        }
        guard FormSupport.isValidEmail(email) else {
            errorMessage = "Enter a valid email address."
            return
        }
        guard let permit = selectedPermit else {
            errorMessage = "Choose a permit."
            return
        }
        guard !selectedDivisionIDs.isEmpty else {
            errorMessage = "Choose at least one zone."
            return
        }
        let start = FormSupport.dayKey(from: startDate)
        let end = FormSupport.dayKey(from: endDate)
        guard end >= start else {
            errorMessage = "The end date has to be the same day or later."
            return
        }
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        let request = PermitWatchRequest(
            name: name,
            email: email,
            permitID: permit.id,
            permitName: permit.name,
            divisionIDs: Array(selectedDivisionIDs).sorted(),
            startDate: start,
            endDate: end,
            groupSize: includeGroupSize ? groupSize : nil
        )
        isSaving = true
        defer { isSaving = false }
        do {
            confirmation = try await client.createPermitWatch(request)
            errorMessage = nil
            appModel.alertName = name
            appModel.alertEmail = email
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
