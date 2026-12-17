import KampScoutKit
import SwiftUI

struct CampsiteDetailView: View {
    let campsite: Campsite
    let facility: Facility
    let client: KampScoutClient?
    @Bindable var appModel: AppModel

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
                heading: "Availability alert",
                detail: "Kamp Scout emails you if \(campsite.listTitle) opens up.",
                initialStart: day.key,
                lockStart: true,
                initialName: appModel.alertName,
                initialEmail: appModel.alertEmail,
                client: client,
                makeAlerts: { name, email, start, end in
                    [
                        AvailabilityAlert(
                            name: name,
                            email: email,
                            campsiteID: campsite.id,
                            campsiteName: facility.name,
                            facilityID: campsite.facilityID ?? facility.id,
                            campsiteNumber: campsite.name,
                            startDate: start,
                            endDate: end
                        ),
                    ]
                },
                onCreated: { message, savedName, savedEmail in
                    appModel.alertName = savedName
                    appModel.alertEmail = savedEmail
                    confirmation = message
                }
            )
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

