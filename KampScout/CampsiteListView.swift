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
                    NavigationLink {
                        CampsiteDetailView(campsite: campsite, facility: facility, client: client)
                    } label: {
                        CampsiteRow(campsite: campsite)
                    }
                }
            }
        }
        .navigationTitle("Campsites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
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

/// One tappable campsite, with a photo when Recreation.gov provided one.
private struct CampsiteRow: View {
    let campsite: Campsite

    var body: some View {
        HStack(spacing: 12) {
            if let image = campsite.gallery.first {
                AsyncImage(url: image.url) { phase in
                    switch phase {
                    case .success(let loaded):
                        loaded.resizable().scaledToFill()
                    default:
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 56, height: 56)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(campsite.listTitle)
                Text(campsite.detailSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
