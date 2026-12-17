import KampScoutKit
import SwiftUI

/// Monthly grid for every site in a campground, including bulk email alerts.
struct CampgroundMonthView: View {
    let facility: Facility
    let client: KampScoutClient?
    @Bindable var appModel: AppModel

    @State private var months = FormSupport.upcomingMonths()
    @State private var monthID = FormSupport.upcomingMonths().first?.id ?? ""
    @State private var grid: CampgroundMonth?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hideNotReservable = false
    @State private var selectedIDs: Set<String> = []
    @State private var dayTap: DayTap?
    @State private var showsBulkAlert = false
    @State private var confirmation: String?

    private var selectedMonth: FormSupport.MonthChoice? {
        months.first { $0.id == monthID } ?? months.first
    }

    private var visibleSites: [CampgroundSiteMonth] {
        guard let grid else {
            return []
        }
        guard hideNotReservable else {
            return grid.sites
        }
        let dates = grid.dates
        return grid.sites.filter { !$0.isEntirelyNotReservable(on: dates) }
    }

    var body: some View {
        List {
            Section {
                Picker("Month", selection: $monthID) {
                    ForEach(months) { month in
                        Text(month.title).tag(month.id)
                    }
                }
                Toggle("Hide not reservable", isOn: $hideNotReservable)
            }

            if isLoading && grid == nil {
                Section {
                    ProgressView("Loading availability")
                }
            } else if let errorMessage, grid == nil {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                    Button("Try again") {
                        Task { await load() }
                    }
                }
            } else if let grid, grid.isFirstComeFirstServed {
                Section {
                    Text("This campground is not reservable. Sites are available on a first-come, first-served basis.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let grid {
                Section {
                    AvailabilityLegend()
                    Text("Tap a reserved, not-yet-released, or checkout date to create an alert. Select sites for a bulk alert.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if !selectedIDs.isEmpty {
                        Button("Alert \(selectedIDs.count) selected") {
                            showsBulkAlert = true
                        }
                    }
                    Button(allVisibleSelected ? "Clear selection" : "Select visible sites") {
                        if allVisibleSelected {
                            selectedIDs.removeAll()
                        } else {
                            selectedIDs = Set(visibleSites.map(\.id))
                        }
                    }
                }
                Section {
                    ForEach(visibleSites) { site in
                        MonthSiteRow(
                            site: site,
                            dates: grid.dates,
                            isSelected: selectedIDs.contains(site.id),
                            onToggle: { toggle(site.id) },
                            onDay: { day in
                                dayTap = DayTap(site: site, day: day)
                            }
                        )
                    }
                }
            }

            if let confirmation {
                Section {
                    Text(confirmation)
                        .foregroundStyle(KampColor.forest)
                }
            }
        }
        .navigationTitle(facility.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: monthID) {
            await load()
        }
        .sheet(item: $dayTap) { tap in
            singleAlert(for: tap)
        }
        .sheet(isPresented: $showsBulkAlert) {
            bulkAlert
        }
    }

    private var allVisibleSelected: Bool {
        !visibleSites.isEmpty && visibleSites.allSatisfy { selectedIDs.contains($0.id) }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func load() async {
        guard let client, let month = selectedMonth else {
            if client == nil {
                errorMessage = KampScoutError.invalidURL.userMessage
            }
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            grid = try await client.campgroundAvailability(facilityID: facility.id, startDate: month.startISO)
            errorMessage = nil
            selectedIDs = []
        } catch let error as KampScoutError {
            grid = nil
            errorMessage = error.userMessage
        } catch {
            grid = nil
            errorMessage = error.localizedDescription
        }
    }

    private func alert(for site: CampgroundSiteMonth, name: String, email: String, start: String, end: String) -> AvailabilityAlert {
        AvailabilityAlert(
            name: name,
            email: email,
            campsiteID: site.id,
            campsiteName: facility.name,
            facilityID: facility.id,
            campsiteNumber: site.site,
            startDate: start,
            endDate: end
        )
    }

    private func singleAlert(for tap: DayTap) -> some View {
        AvailabilityAlertSheet(
            heading: "Availability alert",
            detail: "Kamp Scout emails you if \(tap.site.site) opens up.",
            initialStart: tap.day,
            lockStart: true,
            initialName: appModel.alertName,
            initialEmail: appModel.alertEmail,
            client: client,
            makeAlerts: { name, email, start, end in
                [alert(for: tap.site, name: name, email: email, start: start, end: end)]
            },
            onCreated: remember
        )
    }

    private var bulkAlert: some View {
        let chosen = visibleSites.filter { selectedIDs.contains($0.id) }
        let start = grid?.dates.first ?? FormSupport.dayKey(from: Date())
        return AvailabilityAlertSheet(
            heading: "Bulk alert",
            detail: "Creates one alert for each of the \(chosen.count) selected sites.",
            initialStart: start,
            lockStart: false,
            initialName: appModel.alertName,
            initialEmail: appModel.alertEmail,
            client: client,
            makeAlerts: { name, email, startDate, endDate in
                chosen.map { site in
                    alert(for: site, name: name, email: email, start: startDate, end: endDate)
                }
            },
            onCreated: remember
        )
    }

    private func remember(_ message: String, _ name: String, _ email: String) {
        appModel.alertName = name
        appModel.alertEmail = email
        confirmation = message
    }
}

private struct DayTap: Identifiable {
    let site: CampgroundSiteMonth
    let day: String

    var id: String { "\(site.id)-\(day)" }
}

private struct MonthSiteRow: View {
    let site: CampgroundSiteMonth
    let dates: [String]
    let isSelected: Bool
    let onToggle: () -> Void
    let onDay: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.site.isEmpty ? site.id : site.site)
                    if !site.loop.isEmpty {
                        Text(site.loop)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(dates, id: \.self) { date in
                        dayCell(date)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func dayCell(_ date: String) -> some View {
        let category = SiteAvailability.category(for: site.status(on: date) ?? "")
        let day = CalendarDay.parse(availabilityKey: date)
        let isPast = day.map { $0 < CalendarDay.today() } ?? false
        let shown = isPast ? SiteAvailability.notReservable : category
        let canAlert = !isPast && category.isAlertable
        let label = VStack(spacing: 2) {
            Text(String(date.suffix(2)))
                .font(.caption2.weight(.semibold))
            Text(shown.label)
                .font(.system(size: 8))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .frame(width: 52, height: 44)
        .background(AvailabilityColor.color(for: shown), in: RoundedRectangle(cornerRadius: 6))

        if canAlert {
            Button {
                onDay(date)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(site.site) \(date), \(shown.label)")
        } else {
            label.accessibilityLabel("\(site.site) \(date), \(shown.label)")
        }
    }
}
