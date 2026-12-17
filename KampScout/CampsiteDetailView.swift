import KampScoutKit
import SwiftUI

struct CampsiteDetailView: View {
    let campsite: Campsite
    let facility: Facility
    let client: KampScoutClient?

    @State private var availability: CampsiteAvailability?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var alertDay: CalendarDay?
    @State private var confirmation: String?

    var body: some View {
        ReadableScreen {
            if !campsite.gallery.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(campsite.gallery, id: \.self) { image in
                            AsyncImage(url: image.url) { phase in
                                switch phase {
                                case .success(let loaded):
                                    loaded.resizable().scaledToFill()
                                default:
                                    Color.secondary.opacity(0.15)
                                }
                            }
                            .frame(width: 220, height: 140)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(image.title.isEmpty ? "Campsite photo" : image.title)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            LabeledContent("Type", value: DisplayText.titleCase(campsite.type).isEmpty ? "Campsite" : DisplayText.titleCase(campsite.type))
            LabeledContent("Reservable", value: campsite.reservable ? "Yes" : "No")
            if let loop = campsite.loop {
                LabeledContent("Loop", value: loop)
            }

            if !campsite.attributes.isEmpty {
                Text("Campsite details")
                    .font(.headline)
                ForEach(campsite.attributes, id: \.self) { attribute in
                    LabeledContent(attribute.name, value: DisplayText.titleCase(attribute.value))
                }
            }

            if !campsite.permittedEquipment.isEmpty {
                Text("Permitted equipment")
                    .font(.headline)
                ForEach(campsite.permittedEquipment, id: \.self) { equipment in
                    Text(equipment.label)
                }
            }

            Text("Availability")
                .font(.headline)

            if isLoading && availability == nil {
                ProgressView("Loading availability")
            } else if let errorMessage, availability == nil {
                Text(errorMessage)
                    .foregroundStyle(.red)
                Button("Try again") {
                    Task { await loadAvailability() }
                }
            } else if let availability, availability.isFirstComeFirstServed {
                Text("This campsite is not reservable. It is available on a first-come, first-served basis. To secure it, arrive at the campground in person.")
                    .fixedSize(horizontal: false, vertical: true)
            } else if let availability {
                AvailabilityLegend()
                Text("Tap Reserved, Not Yet Released, or Checkout Only dates to set an email alert.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(availability.months()) { month in
                    MonthCalendar(month: month) { day in
                        alertDay = day
                    }
                }
            }

            if let confirmation {
                Text(confirmation)
                    .foregroundStyle(KampColor.forest)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let recreationURL = URL(string: "https://www.recreation.gov/camping/campsites/\(campsite.id)") {
                Link("View on Recreation.gov", destination: recreationURL)
            }
        }
        .navigationTitle(campsite.listTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .task { await loadAvailability() }
        .sheet(item: $alertDay) { day in
            AvailabilityAlertSheet(
                day: day,
                campsite: campsite,
                facility: facility,
                client: client
            ) { message in
                confirmation = message
            }
        }
    }

    private func loadAvailability() async {
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            availability = try await client.campsiteAvailability(campsiteID: campsite.id)
            errorMessage = nil
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AvailabilityLegend: View {
    private let items: [(SiteAvailability, String)] = [
        (.available, "Available"),
        (.reserved, "Reserved"),
        (.notYetReleased, "Not Yet Released"),
        (.checkout, "Checkout Only"),
        (.notReservable, "Not Reservable"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 8) {
                    Circle()
                        .fill(AvailabilityColor.color(for: item.0))
                        .frame(width: 10, height: 10)
                    Text(item.1)
                        .font(.subheadline)
                }
            }
        }
    }
}

private struct CalendarCell: Identifiable {
    let id: String
    let kind: Kind

    enum Kind {
        case weekday(String)
        case blank
        case day(Int)
    }
}

private struct MonthCalendar: View {
    let month: AvailabilityMonth
    let onSelect: (CalendarDay) -> Void

    private let weekdayLabels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(month.title)
                .font(.headline)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(cells) { cell in
                    switch cell.kind {
                    case .weekday(let label):
                        Text(label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    case .blank:
                        Color.clear.frame(height: 36)
                    case .day(let dayNumber):
                        dayCell(dayNumber)
                    }
                }
            }
        }
    }

    private var cells: [CalendarCell] {
        var result: [CalendarCell] = []
        for (index, label) in weekdayLabels.enumerated() {
            result.append(CalendarCell(id: "weekday-\(index)", kind: .weekday(label)))
        }
        for index in 0 ..< month.leadingBlankCount {
            result.append(CalendarCell(id: "blank-\(index)", kind: .blank))
        }
        if month.dayCount > 0 {
            for dayNumber in 1 ... month.dayCount {
                result.append(CalendarCell(id: "day-\(month.id)-\(dayNumber)", kind: .day(dayNumber)))
            }
        }
        return result
    }

    @ViewBuilder
    private func dayCell(_ dayNumber: Int) -> some View {
        let day = CalendarDay(year: month.year, month: month.month, day: dayNumber)
        let category = month.category(on: dayNumber)
        let isPast = day < CalendarDay.today()
        let shown = isPast ? SiteAvailability.notReservable : (category ?? .notReservable)
        let canAlert = !isPast && (category?.isAlertable ?? false)
        let label = Text("\(dayNumber)")
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(AvailabilityColor.color(for: shown), in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(.white)

        if canAlert {
            Button {
                onSelect(day)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(month.title) \(dayNumber), \(shown.label)")
        } else {
            label.accessibilityLabel("\(month.title) \(dayNumber), \(shown.label)")
        }
    }
}

private enum AvailabilityColor {
    static func color(for category: SiteAvailability) -> Color {
        switch category {
        case .available:
            return Color(red: 0.22, green: 0.55, blue: 0.28)
        case .reserved:
            return Color(red: 0.72, green: 0.24, blue: 0.2)
        case .notYetReleased:
            return Color(red: 0.28, green: 0.42, blue: 0.7)
        case .checkout:
            return Color(red: 0.75, green: 0.55, blue: 0.15)
        case .notReservable:
            return Color(red: 0.62, green: 0.62, blue: 0.64)
        }
    }
}

private struct AvailabilityAlertSheet: View {
    let day: CalendarDay
    let campsite: Campsite
    let facility: Facility
    let client: KampScoutClient?
    let onCreated: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var endDate = Date()
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Kamp Scout emails you if \(campsite.listTitle) opens up.")
                        .font(.subheadline)
                    TextField("Name", text: $name)
                    TextField("Email", text: $email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                    LabeledContent("Start", value: day.key)
                    DatePicker("End", selection: $endDate, displayedComponents: .date)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Availability alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Cancel") { dismiss() }
                Button(isSaving ? "Saving" : "Create") {
                    Task { await create() }
                }
                .disabled(isSaving)
            }
            .onAppear {
                endDate = day.date() ?? Date()
            }
        }
    }

    private func create() async {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Enter your name."
            return
        }
        guard isValidEmail(trimmedEmail) else {
            errorMessage = "Enter a valid email address."
            return
        }
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        let endKey = endDateKey(endDate)
        guard endKey >= day.key else {
            errorMessage = "The end date has to be the same day or later."
            return
        }
        let alert = AvailabilityAlert(
            name: trimmedName,
            email: trimmedEmail,
            campsiteID: campsite.id,
            campsiteName: facility.name,
            facilityID: campsite.facilityID ?? facility.id,
            campsiteNumber: campsite.name,
            startDate: day.key,
            endDate: endKey
        )
        isSaving = true
        defer { isSaving = false }
        do {
            let message = try await client.createAvailabilityAlert(alert)
            onCreated(message)
            dismiss()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func endDateKey(_ date: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = CalendarDay(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
        return day.key
    }

    private func isValidEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else {
            return false
        }
        let domain = String(parts[1])
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") && !domain.contains(" ")
    }
}
