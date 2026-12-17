import KampScoutKit
import MapKit
import SwiftUI

/// Campsite explorer: reservable and loop filters, list or map, and the month grid.
struct CampsiteListView: View {
    let facility: Facility
    let client: KampScoutClient?
    @Bindable var appModel: AppModel

    @State private var campsites: [Campsite] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var reservableOnly = false
    @State private var selectedLoops: Set<String> = []
    @State private var viewMode = SearchResultsMode.list
    @State private var mapSelection: Campsite?

    private var loops: [String] {
        Array(Set(campsites.compactMap(\.loop))).sorted()
    }

    private var visibleCampsites: [Campsite] {
        let filter = CampsiteListFilter(reservableOnly: reservableOnly, loops: selectedLoops)
        return campsites.filter { filter.matches($0) }
    }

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
                List {
                    Section {
                        Toggle("Reservable only", isOn: $reservableOnly)
                        if !loops.isEmpty {
                            Text("Turn a loop on to limit the list. Leave them off to show every loop.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            ForEach(loops, id: \.self) { loop in
                                Toggle(loop, isOn: loopBinding(loop))
                            }
                        }
                        Picker("View", selection: $viewMode) {
                            Text("List").tag(SearchResultsMode.list)
                            Text("Map").tag(SearchResultsMode.map)
                        }
                        .pickerStyle(.segmented)
                        Text("Showing \(visibleCampsites.count) of \(campsites.count) sites")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if viewMode == .map {
                        Section {
                            CampsiteResultsMap(campsites: visibleCampsites, selection: $mapSelection)
                                .frame(height: 360)
                                .listRowInsets(EdgeInsets())
                        }
                    } else if visibleCampsites.isEmpty {
                        Section {
                            Text("No campsites match these filters.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Section {
                            ForEach(visibleCampsites) { campsite in
                                NavigationLink {
                                    CampsiteDetailView(
                                        campsite: campsite,
                                        facility: facility,
                                        client: client,
                                        appModel: appModel
                                    )
                                } label: {
                                    CampsiteRow(campsite: campsite)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Campsites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            NavigationLink("Month") {
                CampgroundMonthView(facility: facility, client: client, appModel: appModel)
            }
        }
        .navigationDestination(item: $mapSelection) { campsite in
            CampsiteDetailView(
                campsite: campsite,
                facility: facility,
                client: client,
                appModel: appModel
            )
        }
        .task { await load() }
    }

    private func loopBinding(_ loop: String) -> Binding<Bool> {
        Binding(
            get: { selectedLoops.contains(loop) },
            set: { isOn in
                if isOn {
                    selectedLoops.insert(loop)
                } else {
                    selectedLoops.remove(loop)
                }
            }
        )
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

/// Map pins for campsites that included coordinates.
private struct CampsiteResultsMap: View {
    let campsites: [Campsite]
    @Binding var selection: Campsite?

    private var pins: [CampsitePin] {
        campsites.compactMap { campsite in
            guard let coordinate = campsite.coordinate else {
                return nil
            }
            return CampsitePin(
                campsite: campsite,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        }
    }

    var body: some View {
        if pins.isEmpty {
            ContentUnavailableView(
                "No map pins",
                systemImage: "map",
                description: Text("These campsites did not include coordinates.")
            )
        } else {
            Map(selection: $selection) {
                ForEach(pins) { pin in
                    Marker(
                        pin.campsite.listTitle,
                        coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    )
                    .tag(pin.campsite)
                }
            }
        }
    }
}

private struct CampsitePin: Identifiable {
    let campsite: Campsite
    let latitude: Double
    let longitude: Double

    var id: String { campsite.id }
}
