import KampScoutKit
import MapKit
import SwiftUI

/// Campground search with the website's keyword, state, place, radius, paging, and map.
struct SearchView: View {
    @Bindable var appModel: AppModel
    @State private var model = SearchModel()
    @State private var showsSettings = false
    @State private var mapSelection: Facility?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Campground name", text: $model.keyword)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.search)
                        .onSubmit { model.search(using: appModel.client) }
                    Picker("State", selection: $model.stateCode) {
                        Text("Any state").tag("")
                        ForEach(USState.all) { state in
                            Text(state.name).tag(state.code)
                        }
                    }
                    TextField("City, county, ZIP, or address", text: $model.placeQuery)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onChange(of: model.placeQuery) {
                            model.placeQueryChanged(using: appModel.client)
                        }
                    if model.isLookingUpPlaces {
                        ProgressView("Looking up places")
                    }
                    ForEach(model.suggestions) { place in
                        Button(place.name) {
                            model.select(place)
                        }
                    }
                    Picker("Radius", selection: $model.radiusMiles) {
                        Text("5 miles").tag(5)
                        Text("10 miles").tag(10)
                        Text("25 miles").tag(25)
                    }
                    .disabled(model.selectedPlace == nil)
                    Button {
                        model.search(using: appModel.client)
                    } label: {
                        HStack {
                            if model.isLoading && !model.isLoadingMore {
                                ProgressView()
                            }
                            Text(model.isLoading && !model.isLoadingMore ? "Searching" : "Search")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KampColor.forest)
                    .disabled(model.isLoading)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    Button("Clear") {
                        model.clear()
                    }
                } footer: {
                    Text("Pick a place to search within 5, 10, or 25 miles. The default is 25 miles.")
                }

                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                if !model.facilities.isEmpty {
                    Section {
                        Picker("Results", selection: $model.viewMode) {
                            Text("List").tag(SearchResultsMode.list)
                            Text("Map").tag(SearchResultsMode.map)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if model.viewMode == .map && !model.facilities.isEmpty {
                    Section {
                        FacilityResultsMap(facilities: model.facilities, selection: $mapSelection)
                            .frame(height: 320)
                            .listRowInsets(EdgeInsets())
                    }
                }

                if model.viewMode == .list {
                    Section {
                        if model.facilities.isEmpty && !model.isLoading && model.errorMessage == nil {
                            Text("Search by name, state, or a place.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(model.facilities) { facility in
                            NavigationLink(value: facility) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(facility.name)
                                        .font(.headline)
                                    HStack {
                                        if !facility.typeDescription.isEmpty {
                                            Text(facility.typeDescription)
                                        }
                                        if facility.reservable {
                                            Text("Reservable")
                                        }
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        if model.hasMore {
                            Button(model.isLoadingMore ? "Loading more" : "Load more") {
                                model.loadMore(using: appModel.client)
                            }
                            .disabled(model.isLoading)
                        }
                    } header: {
                        if model.totalCount > 0 {
                            Text("\(model.facilities.count) of \(model.totalCount)")
                        }
                    }
                }
            }
            .navigationTitle("Kamp Scout")
            .navigationDestination(for: Facility.self) { facility in
                FacilityDetailView(facility: facility, client: appModel.client, appModel: appModel)
            }
            .navigationDestination(item: $mapSelection) { facility in
                FacilityDetailView(facility: facility, client: appModel.client, appModel: appModel)
            }
            .toolbar {
                Button("API") { showsSettings = true }
            }
            .sheet(isPresented: $showsSettings) {
                NavigationStack {
                    SettingsView(appModel: appModel)
                }
            }
        }
    }
}

enum SearchResultsMode: String, Hashable {
    case list
    case map
}

/// Map pins for campgrounds that included coordinates.
struct FacilityResultsMap: View {
    let facilities: [Facility]
    @Binding var selection: Facility?

    private var pins: [FacilityPin] {
        facilities.compactMap { facility in
            guard let latitude = facility.latitude, let longitude = facility.longitude else {
                return nil
            }
            return FacilityPin(facility: facility, latitude: latitude, longitude: longitude)
        }
    }

    var body: some View {
        if pins.isEmpty {
            ContentUnavailableView(
                "No map pins",
                systemImage: "map",
                description: Text("These campgrounds did not include coordinates.")
            )
        } else {
            Map(selection: $selection) {
                ForEach(pins) { pin in
                    Marker(
                        pin.facility.name,
                        coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    )
                    .tag(pin.facility)
                }
            }
        }
    }
}

private struct FacilityPin: Identifiable {
    let facility: Facility
    let latitude: Double
    let longitude: Double

    var id: String { facility.id }
}

@MainActor
@Observable
final class SearchModel {
    var keyword = ""
    var stateCode = ""
    var placeQuery = ""
    var suggestions: [PlaceSuggestion] = []
    var selectedPlace: PlaceSuggestion?
    var radiusMiles = 25
    var viewMode = SearchResultsMode.list
    var facilities: [Facility] = []
    var totalCount = 0
    var isLoading = false
    var isLoadingMore = false
    var isLookingUpPlaces = false
    var errorMessage: String?

    private var nextOffset = 0
    private var lastPageCount = 0
    private var searchTask: Task<Void, Never>?
    private var placeTask: Task<Void, Never>?

    var hasMore: Bool {
        guard !facilities.isEmpty else {
            return false
        }
        if totalCount > 0 {
            return facilities.count < totalCount
        }
        return lastPageCount >= 50
    }

    func clear() {
        searchTask?.cancel()
        placeTask?.cancel()
        keyword = ""
        stateCode = ""
        placeQuery = ""
        suggestions = []
        selectedPlace = nil
        radiusMiles = 25
        facilities = []
        totalCount = 0
        nextOffset = 0
        lastPageCount = 0
        errorMessage = nil
        isLoading = false
        isLoadingMore = false
        isLookingUpPlaces = false
    }

    func select(_ place: PlaceSuggestion) {
        selectedPlace = place
        placeQuery = place.name
        suggestions = []
        if let stateCode = place.stateCode, !stateCode.isEmpty {
            self.stateCode = stateCode
        }
    }

    func placeQueryChanged(using client: KampScoutClient?) {
        if selectedPlace?.name == placeQuery {
            suggestions = []
            isLookingUpPlaces = false
            return
        }
        selectedPlace = nil
        placeTask?.cancel()
        let query = placeQuery
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else {
            suggestions = []
            isLookingUpPlaces = false
            return
        }
        guard let client else {
            suggestions = []
            return
        }
        isLookingUpPlaces = true
        placeTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled {
                return
            }
            do {
                let places = try await client.searchPlaces(query)
                if Task.isCancelled {
                    return
                }
                suggestions = places
                isLookingUpPlaces = false
            } catch {
                if Task.isCancelled {
                    return
                }
                suggestions = []
                isLookingUpPlaces = false
            }
        }
    }

    func search(using client: KampScoutClient?) {
        load(using: client, appending: false)
    }

    func loadMore(using client: KampScoutClient?) {
        load(using: client, appending: true)
    }

    private func load(using client: KampScoutClient?, appending: Bool) {
        let draft = placeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !draft.isEmpty && selectedPlace == nil {
            errorMessage = "Choose a location from the suggestions list to search near that place."
            return
        }
        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKeyword.isEmpty || !stateCode.isEmpty || selectedPlace != nil else {
            errorMessage = "Enter a campground name, choose a state, or pick a location."
            return
        }
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        searchTask?.cancel()
        let stateName = USState.all.first { $0.code == stateCode }?.name ?? ""
        let query = stateName.isEmpty
            ? trimmedKeyword
            : "\(trimmedKeyword) \(stateName)".trimmingCharacters(in: .whitespacesAndNewlines)
        let offset = appending ? nextOffset : 0
        let request = FacilitySearchRequest(
            keyword: query,
            stateCode: stateCode,
            latitude: selectedPlace?.latitude,
            longitude: selectedPlace?.longitude,
            radiusMiles: selectedPlace == nil ? nil : Double(radiusMiles),
            limit: 50,
            offset: offset
        )
        isLoading = true
        isLoadingMore = appending
        if !appending {
            errorMessage = nil
        }
        searchTask = Task {
            do {
                let page = try await client.searchFacilities(request)
                if Task.isCancelled {
                    return
                }
                if appending {
                    facilities = merge(facilities, page.facilities)
                } else {
                    facilities = page.facilities
                }
                totalCount = page.totalCount
                lastPageCount = page.facilities.count
                nextOffset = offset + 50
                if facilities.isEmpty {
                    errorMessage = "No campgrounds matched that search."
                } else if !appending {
                    errorMessage = nil
                }
            } catch is CancellationError {
                return
            } catch let error as KampScoutError {
                if Task.isCancelled {
                    return
                }
                if !appending {
                    facilities = []
                    totalCount = 0
                }
                errorMessage = error.userMessage
            } catch {
                if Task.isCancelled {
                    return
                }
                if !appending {
                    facilities = []
                    totalCount = 0
                }
                errorMessage = error.localizedDescription
            }
            isLoading = false
            isLoadingMore = false
        }
    }

    private func merge(_ current: [Facility], _ incoming: [Facility]) -> [Facility] {
        var seen = Set(current.map(\.id))
        var combined = current
        for facility in incoming where seen.insert(facility.id).inserted {
            combined.append(facility)
        }
        return combined
    }
}
