import KampScoutKit
import SwiftUI

struct CampsiteListView: View {
    let facility: Facility
    let client: KampScoutClient?

    @State private var campsites: [Campsite] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && campsites.isEmpty {
                ProgressView("Loading campsites")
            } else if let errorMessage, campsites.isEmpty {
                ContentUnavailableView(
                    "Campsites unavailable",
                    systemImage: "tent",
                    description: Text(errorMessage)
                )
            } else if campsites.isEmpty {
                ContentUnavailableView(
                    "No campsites",
                    systemImage: "tent",
                    description: Text("This campground did not return any sites.")
                )
            } else {
                List(campsites) { campsite in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(campsite.listTitle)
                        Text(campsite.reservable ? "Reservable" : "Not reservable")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Campsites")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            campsites = try await client.campsites(facilityID: facility.id)
            errorMessage = nil
        } catch let error as KampScoutError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
