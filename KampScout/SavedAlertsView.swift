import KampScoutKit
import SwiftUI

/// Manage Alerts: campsite watches and wilderness permit watches for one email.
struct SavedAlertsView: View {
    @Bindable var appModel: AppModel

    @State private var alerts: [SavedAlert] = []
    @State private var watches: [PermitWatch] = []
    @State private var stats: AlertStats?
    @State private var query = ""
    @State private var sort = AlertSort.campground
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var pendingDelete: DeleteRequest?
    @State private var lookedUp = false

    private var filteredAlerts: [SavedAlert] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = alerts.filter { alert in
            guard !needle.isEmpty else {
                return true
            }
            let haystack = [
                alert.campsiteName,
                alert.siteLabel,
                alert.startDate,
                alert.endDate,
            ].joined(separator: " ").lowercased()
            return haystack.contains(needle)
        }
        switch sort {
        case .campground:
            return matched.sorted {
                $0.campsiteName.localizedCaseInsensitiveCompare($1.campsiteName) == .orderedAscending
            }
        case .date:
            return matched.sorted { $0.startDate < $1.startDate }
        case .monitoring:
            return matched.sorted { lhs, rhs in
                if lhs.monitoringActive == rhs.monitoringActive {
                    return lhs.siteLabel < rhs.siteLabel
                }
                return lhs.monitoringActive && !rhs.monitoringActive
            }
        }
    }

    private var groups: [AlertGroup] {
        let grouped = Dictionary(grouping: filteredAlerts, by: \.campsiteName)
        var result = grouped.map { name, rows in
            AlertGroup(
                name: name.isEmpty ? "Unknown campground" : name,
                alerts: rows.sorted {
                    $0.siteLabel.localizedStandardCompare($1.siteLabel) == .orderedAscending
                }
            )
        }
        switch sort {
        case .campground:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .date:
            result.sort { earliestStart($0) < earliestStart($1) }
        case .monitoring:
            result.sort { lhs, rhs in
                let left = activeRatio(lhs)
                let right = activeRatio(rhs)
                if left != right {
                    return left > right
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
        return result
    }

    private func earliestStart(_ group: AlertGroup) -> String {
        group.alerts.map(\.startDate).min() ?? ""
    }

    private func activeRatio(_ group: AlertGroup) -> Double {
        guard !group.alerts.isEmpty else {
            return 0
        }
        let active = group.alerts.filter(\.monitoringActive).count
        return Double(active) / Double(group.alerts.count)
    }

    private var allMonitoringOn: Bool {
        !alerts.isEmpty && alerts.allSatisfy(\.monitoringActive)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Email", text: $appModel.alertEmail)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .onSubmit { Task { await load() } }
                    Button(isLoading ? "Looking up" : "Look up alerts") {
                        Task { await load() }
                    }
                    .disabled(isLoading)
                } footer: {
                    Text("Uses the same email lookup as Manage Alerts on kampscout.com.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .foregroundStyle(KampColor.forest)
                    }
                }

                if let stats {
                    Section("Statistics") {
                        LabeledContent("Total reservations", value: "\(stats.totalReservations)")
                        LabeledContent("Active monitoring", value: "\(stats.activeMonitoring)")
                        LabeledContent("Notifications sent", value: "\(stats.successfulNotifications)")
                        LabeledContent("Availability checks", value: "\(stats.totalAttempts)")
                    }
                }

                if lookedUp {
                    Section {
                        TextField("Filter by campground, site, or date", text: $query)
                        Picker("Sort", selection: $sort) {
                            ForEach(AlertSort.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        if !alerts.isEmpty {
                            Button(allMonitoringOn ? "Disable all monitoring" : "Enable all monitoring") {
                                Task { await setAllMonitoring(active: !allMonitoringOn) }
                            }
                            Button("Delete all alerts", role: .destructive) {
                                pendingDelete = DeleteRequest(title: "Delete all alerts?", ids: alerts.map(\.id))
                            }
                        }
                    }

                    if alerts.isEmpty {
                        Section {
                            Text("No campsite alerts for this email.")
                                .foregroundStyle(.secondary)
                        }
                    } else if groups.isEmpty {
                        Section {
                            Text("No alerts match that filter.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(groups) { group in
                            Section(group.name) {
                                Button(group.alerts.allSatisfy(\.monitoringActive) ? "Disable this campground" : "Enable this campground") {
                                    Task { await setMonitoring(ids: group.alerts.map(\.id), active: !group.alerts.allSatisfy(\.monitoringActive)) }
                                }
                                Button("Delete this campground", role: .destructive) {
                                    pendingDelete = DeleteRequest(
                                        title: "Delete alerts for \(group.name)?",
                                        ids: group.alerts.map(\.id)
                                    )
                                }
                                ForEach(group.alerts) { alert in
                                    SavedAlertRow(
                                        alert: alert,
                                        client: appModel.client,
                                        appModel: appModel,
                                        onMonitoring: { active in
                                            Task { await setOneMonitoring(alert, active: active) }
                                        },
                                        onDelete: {
                                            pendingDelete = DeleteRequest(title: "Delete this alert?", ids: [alert.id])
                                        }
                                    )
                                }
                            }
                        }
                    }

                    Section("Permit watches") {
                        if watches.isEmpty {
                            Text("No active permit watches for this email.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(watches) { watch in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(watch.permitName)
                                    .font(.headline)
                                Text("\(watch.startDate) – \(watch.endDate)")
                                    .font(.subheadline)
                                Text(watch.divisionIDs.isEmpty ? "Zones: none listed" : "Zones: \(watch.divisionIDs.joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button("Disable watch", role: .destructive) {
                                    Task { await disable(watch) }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Alerts")
            .confirmationDialog(
                pendingDelete?.title ?? "Delete alerts?",
                isPresented: deletePresented,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let pendingDelete {
                        Task { await delete(ids: pendingDelete.ids) }
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingDelete = nil
                }
            }
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { isPresented in
                if !isPresented {
                    pendingDelete = nil
                }
            }
        )
    }

    private func load() async {
        let email = appModel.alertEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FormSupport.isValidEmail(email) else {
            errorMessage = "Enter a valid email address."
            return
        }
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            alerts = try await client.savedAlerts(email: email)
            watches = try await client.permitWatches(email: email)
            stats = try await client.alertStats(email: email)
            lookedUp = true
            errorMessage = nil
            appModel.alertEmail = email
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setOneMonitoring(_ alert: SavedAlert, active: Bool) async {
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        do {
            try await client.setAlertMonitoring(id: alert.id, active: active)
            await load()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setAllMonitoring(active: Bool) async {
        await setMonitoring(ids: nil, active: active)
    }

    private func setMonitoring(ids: [Int]?, active: Bool) async {
        let email = appModel.alertEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        do {
            try await client.setMonitoring(email: email, active: active, ids: ids)
            statusMessage = active ? "Monitoring enabled." : "Monitoring disabled."
            await load()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(ids: [Int]) async {
        let email = appModel.alertEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        pendingDelete = nil
        do {
            if ids.count == 1, let only = ids.first {
                try await client.deleteSavedAlert(id: only)
            } else {
                try await client.deleteSavedAlerts(email: email, ids: ids)
            }
            statusMessage = "Alert deleted."
            await load()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func disable(_ watch: PermitWatch) async {
        let email = appModel.alertEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = appModel.client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        do {
            try await client.disablePermitWatch(id: watch.id, email: email)
            statusMessage = "Permit watch disabled."
            await load()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private enum AlertSort: String, CaseIterable, Identifiable {
    case campground
    case date
    case monitoring

    var id: String { rawValue }

    var label: String {
        switch self {
        case .campground:
            return "Campground"
        case .date:
            return "Date"
        case .monitoring:
            return "Monitoring"
        }
    }
}

private struct AlertGroup: Identifiable {
    let name: String
    let alerts: [SavedAlert]

    var id: String { name }
}

private struct DeleteRequest: Identifiable {
    let title: String
    let ids: [Int]

    var id: String { "\(title)-\(ids.map(String.init).joined(separator: ","))" }
}

private struct SavedAlertRow: View {
    let alert: SavedAlert
    let client: KampScoutClient?
    @Bindable var appModel: AppModel
    let onMonitoring: (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(alert.siteLabel)
                .font(.headline)
            Text("\(alert.startDate) – \(alert.endDate)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Toggle("Monitoring", isOn: Binding(
                get: { alert.monitoringActive },
                set: { onMonitoring($0) }
            ))
            NavigationLink("View campsite") {
                AlertCampsiteLoader(alert: alert, client: client, appModel: appModel)
            }
            Button("Delete", role: .destructive, action: onDelete)
        }
        .padding(.vertical, 4)
    }
}

/// Loads one campsite so a saved alert can open the same detail screen as search.
private struct AlertCampsiteLoader: View {
    let alert: SavedAlert
    let client: KampScoutClient?
    @Bindable var appModel: AppModel

    @State private var campsite: Campsite?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let campsite {
                CampsiteDetailView(
                    campsite: campsite,
                    facility: facility,
                    client: client,
                    appModel: appModel
                )
            } else if isLoading {
                ProgressView("Loading campsite")
            } else {
                ContentUnavailableView(
                    "Campsite unavailable",
                    systemImage: "tent",
                    description: Text(errorMessage ?? "This site could not be loaded.")
                )
            }
        }
        .task { await load() }
    }

    private var facility: Facility {
        Facility(
            id: alert.facilityID,
            name: alert.campsiteName,
            typeDescription: "",
            phone: "",
            email: "",
            latitude: nil,
            longitude: nil,
            descriptionHTML: "",
            reservable: true,
            primaryImageURL: nil
        )
    }

    private func load() async {
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            isLoading = false
            return
        }
        do {
            campsite = try await client.campsite(id: alert.campsiteID)
            errorMessage = nil
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
