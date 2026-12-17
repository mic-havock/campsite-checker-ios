import KampScoutKit
import SwiftUI

/// Campground keyword and state search, the same first step as the website.
struct SearchView: View {
    @Bindable var appModel: AppModel
    @State private var model = SearchModel()
    @State private var showsSettings = false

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
                    Button {
                        model.search(using: appModel.client)
                    } label: {
                        HStack {
                            if model.isLoading {
                                ProgressView()
                            }
                            Text(model.isLoading ? "Searching" : "Search")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KampColor.forest)
                    .disabled(model.isLoading || !model.canSearch)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    if model.facilities.isEmpty && !model.isLoading && model.errorMessage == nil {
                        Text("Search by name, state, or both.")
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
                } header: {
                    if model.totalCount > 0 {
                        Text("\(model.facilities.count) of \(model.totalCount)")
                    }
                }
            }
            .navigationTitle("Kamp Scout")
            .navigationDestination(for: Facility.self) { facility in
                FacilityDetailView(facility: facility, client: appModel.client)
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

@MainActor
@Observable
final class SearchModel {
    var keyword = ""
    var stateCode = ""
    var facilities: [Facility] = []
    var totalCount = 0
    var isLoading = false
    var errorMessage: String?

    var canSearch: Bool {
        !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !stateCode.isEmpty
    }

    private var task: Task<Void, Never>?

    func search(using client: KampScoutClient?) {
        task?.cancel()
        guard canSearch else {
            errorMessage = "Enter a campground name or choose a state."
            return
        }
        guard let client else {
            errorMessage = KampScoutError.invalidURL.userMessage
            return
        }
        let request = FacilitySearchRequest(
            keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines),
            stateCode: stateCode
        )
        isLoading = true
        errorMessage = nil
        task = Task {
            do {
                let page = try await client.searchFacilities(request)
                if Task.isCancelled { return }
                facilities = page.facilities
                totalCount = page.totalCount
                if page.facilities.isEmpty {
                    errorMessage = "No campgrounds matched that search."
                }
            } catch is CancellationError {
                return
            } catch let error as KampScoutError {
                if Task.isCancelled { return }
                facilities = []
                totalCount = 0
                errorMessage = error.userMessage
            } catch {
                if Task.isCancelled { return }
                facilities = []
                totalCount = 0
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
