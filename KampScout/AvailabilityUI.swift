import KampScoutKit
import SwiftUI

/// Color key shared by the campsite calendar and the campground month grid.
struct AvailabilityLegend: View {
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

enum AvailabilityColor {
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

/// Name, email, and date range for one campsite or a bulk set of campsites.
struct AvailabilityAlertSheet: View {
    let heading: String
    let detail: String
    let initialStart: String
    let lockStart: Bool
    let initialName: String
    let initialEmail: String
    let client: KampScoutClient?
    let makeAlerts: (_ name: String, _ email: String, _ start: String, _ end: String) -> [AvailabilityAlert]
    let onCreated: (_ message: String, _ name: String, _ email: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var startDate = Date()
    @State private var endDate = Date()
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(detail)
                        .font(.subheadline)
                    TextField("Name", text: $name)
                    TextField("Email", text: $email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                    if lockStart {
                        LabeledContent("Start", value: initialStart)
                    } else {
                        DatePicker("Start", selection: $startDate, displayedComponents: .date)
                    }
                    DatePicker("End", selection: $endDate, displayedComponents: .date)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Cancel") { dismiss() }
                Button(isSaving ? "Saving" : "Create") {
                    Task { await create() }
                }
                .disabled(isSaving)
            }
            .onAppear {
                if name.isEmpty {
                    name = initialName
                }
                if email.isEmpty {
                    email = initialEmail
                }
                startDate = FormSupport.date(from: initialStart)
                endDate = startDate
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
        guard FormSupport.isValidEmail(trimmedEmail) else {
            errorMessage = "Enter a valid email address."
            return
        }
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        let startKey = lockStart ? initialStart : FormSupport.dayKey(from: startDate)
        let endKey = FormSupport.dayKey(from: endDate)
        guard endKey >= startKey else {
            errorMessage = "The end date has to be the same day or later."
            return
        }
        let alerts = makeAlerts(trimmedName, trimmedEmail, startKey, endKey)
        guard !alerts.isEmpty else {
            errorMessage = "Choose at least one campsite."
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let message = try await client.createAvailabilityAlerts(alerts)
            onCreated(message, trimmedName, trimmedEmail)
            dismiss()
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
