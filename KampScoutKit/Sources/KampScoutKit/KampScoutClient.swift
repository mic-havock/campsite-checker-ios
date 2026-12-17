import Foundation
#if canImport(FoundationNetworking)
@preconcurrency import FoundationNetworking
#endif

/// Calls the Kamp Scout API (`ridb-backend`), not Recreation.gov directly.
public struct KampScoutClient: Sendable {
    public let baseURL: URL
    private let session: URLSession

    /// `baseURL` is the API root, for example `https://api.kampscout.com/api`.
    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// Accepts an http or https URL and drops a trailing slash.
    public static func makeBaseURL(from string: String) -> URL? {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return nil
        }
        guard scheme == "http" || scheme == "https", url.host != nil else {
            return nil
        }
        return url
    }

    /// Searches campgrounds by keyword and optional state code.
    public func searchFacilities(_ request: FacilitySearchRequest) async throws -> FacilitySearchPage {
        guard let url = request.url(relativeTo: baseURL) else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        let envelope: RecordEnvelope<Facility>
        do {
            envelope = try JSONDecoder().decode(RecordEnvelope<Facility>.self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
        let total = envelope.totalCount ?? envelope.records.count
        return FacilitySearchPage(facilities: envelope.records, totalCount: total)
    }

    /// Loads campsites for one facility, hiding placeholder rows and sorting by name.
    public func campsites(facilityID: String) async throws -> [Campsite] {
        let encodedID = try encodedPathID(facilityID)
        guard let url = endpoint("facilities/\(encodedID)/campsites") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        let campsites = try decodeCampsites(data)
        return campsites
            .filter(\.isDisplayable)
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// One campsite, from `GET /api/campsites/:id`.
    /// Recreation.gov sometimes wraps the row in RECDATA and sometimes returns it directly.
    public func campsite(id: String) async throws -> Campsite {
        let encodedID = try encodedPathID(id)
        guard let url = endpoint("campsites/\(encodedID)") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        if let direct = try? JSONDecoder().decode(Campsite.self, from: data), !direct.id.isEmpty {
            return direct
        }
        let rows = try decodeCampsites(data)
        guard let first = rows.first else {
            throw KampScoutError.decoding("Campsite payload did not include a site.")
        }
        return first
    }

    /// Loads the availability calendar for one campsite.
    public func campsiteAvailability(campsiteID: String) async throws -> CampsiteAvailability {
        let encodedID = try encodedPathID(campsiteID)
        guard let url = endpoint("campsites/availability/\(encodedID)") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode(CampsiteAvailability.self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Creates an email alert for a reserved, not-yet-released, or checkout-only date.
    public func createAvailabilityAlert(_ alert: AvailabilityAlert) async throws -> String {
        guard let url = endpoint("reservations") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try alert.jsonBody()
        let data = try await load(request)
        let decoded = try? JSONDecoder().decode(AlertResult.self, from: data)
        if let message = decoded?.message, !message.isEmpty {
            return message
        }
        return "Alert created. A confirmation email is on the way."
    }

    /// Creates one alert per campsite, matching the website's bulk grid action.
    public func createAvailabilityAlerts(_ alerts: [AvailabilityAlert]) async throws -> String {
        guard !alerts.isEmpty else {
            throw KampScoutError.invalidURL
        }
        if alerts.count == 1, let only = alerts.first {
            return try await createAvailabilityAlert(only)
        }
        guard let url = endpoint("reservations/bulk") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try AvailabilityAlert.bulkJSONBody(alerts)
        let data = try await load(request)
        let decoded = try? JSONDecoder().decode(AlertResult.self, from: data)
        if let message = decoded?.message, !message.isEmpty {
            return message
        }
        return "Alerts created. A confirmation email is on the way."
    }

    /// Monthly grid for every site in a campground.
    public func campgroundAvailability(facilityID: String, startDate: String) async throws -> CampgroundMonth {
        let encodedID = try encodedPathID(facilityID)
        guard let endpointURL = endpoint("campsites/\(encodedID)/availability"),
              var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false)
        else {
            throw KampScoutError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "startDate", value: startDate)]
        guard let url = components.url else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode(CampgroundMonth.self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// City, ZIP, and address suggestions. Queries shorter than 3 characters return nothing.
    public func searchPlaces(_ query: String) async throws -> [PlaceSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else {
            return []
        }
        guard var components = URLComponents(string: "https://nominatim.openstreetmap.org/search") else {
            throw KampScoutError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "addressdetails", value: "1"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "countrycodes", value: "us"),
        ]
        guard let url = components.url else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("KampScout/1.0", forHTTPHeaderField: "User-Agent")
        let data = try await load(request)
        do {
            return try JSONDecoder().decode([NominatimPlace].self, from: data).compactMap(\.suggestion)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Curated wilderness permits.
    public func permitCatalog() async throws -> [WildernessPermit] {
        guard let url = endpoint("permits/catalog") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode([WildernessPermit].self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Camps and zones for one permit.
    public func permitDivisions(permitID: String) async throws -> [PermitDivision] {
        let encodedID = try encodedPathID(permitID)
        guard let url = endpoint("permits/\(encodedID)/divisions") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode([PermitDivision].self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Creates a permit watch and returns the server message.
    public func createPermitWatch(_ requestBody: PermitWatchRequest) async throws -> String {
        guard let url = endpoint("permits/watches") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try requestBody.jsonBody()
        let data = try await load(request)
        let decoded = try? JSONDecoder().decode(AlertResult.self, from: data)
        if let message = decoded?.message, !message.isEmpty {
            return message
        }
        return "Permit alert created. A confirmation email is on the way."
    }

    /// Permit watches for an email. The website lists active watches.
    public func permitWatches(email: String) async throws -> [PermitWatch] {
        guard let url = emailQuery("permits/watches", email: email) else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode([PermitWatch].self, from: data).filter(\.monitoringActive)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Stops a permit watch. The API answers with an HTML page.
    public func disablePermitWatch(id: String, email: String) async throws {
        let encodedID = try encodedPathID(id)
        let encodedEmail = email.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? email
        guard let url = endpoint("permits/watches/disable/\(encodedID)/\(encodedEmail)") else {
            throw KampScoutError.invalidURL
        }
        _ = try await load(url)
    }

    /// Active campsite alerts for an email. The website uses the active list.
    /// A 404 from the older route means that email has no alerts.
    public func savedAlerts(email: String) async throws -> [SavedAlert] {
        guard let url = emailQuery("user/reservations/active", email: email) else {
            throw KampScoutError.invalidURL
        }
        let data: Data
        do {
            data = try await load(url)
        } catch let error as KampScoutError {
            if case .httpStatus(404, _) = error {
                return []
            }
            throw error
        }
        do {
            let page = try JSONDecoder().decode(SavedAlertPage.self, from: data)
            return page.reservations.filter { !$0.userDeleted }
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Turns monitoring on or off for one campsite alert.
    public func setAlertMonitoring(id: Int, active: Bool) async throws {
        guard let url = endpoint("user/reservations/\(id)/monitoring") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(MonitoringBody(active: active))
        _ = try await load(request)
    }

    /// Hides an alert the way Manage Alerts does.
    public func deleteSavedAlert(id: Int) async throws {
        guard let url = endpoint("user/reservations/\(id)/user-delete") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        _ = try await load(request)
    }

    /// Totals for the alerts screen.
    public func alertStats(email: String) async throws -> AlertStats {
        guard let url = emailQuery("user/stats/active", email: email) else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        do {
            return try JSONDecoder().decode(AlertStats.self, from: data)
        } catch {
            throw KampScoutError.decoding(String(describing: error))
        }
    }

    /// Turns monitoring on or off for every alert, or for the given ids.
    public func setMonitoring(email: String, active: Bool, ids: [Int]? = nil) async throws {
        guard let url = endpoint("user/reservations/batch/monitoring") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(BatchMonitoringBody(email: email, active: active, ids: ids))
        _ = try await load(request)
    }

    /// Hides several alerts for one email.
    public func deleteSavedAlerts(email: String, ids: [Int]) async throws {
        guard !ids.isEmpty else {
            return
        }
        guard let url = endpoint("user/reservations/batch/user-delete") else {
            throw KampScoutError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(BatchDeleteBody(emailAddress: email, ids: ids))
        _ = try await load(request)
    }

    private func emailQuery(_ path: String, email: String) -> URL? {
        guard let url = endpoint(path),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "email", value: email)]
        return components.url
    }

    private func encodedPathID(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw KampScoutError.invalidURL
        }
        return trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
    }

    private func endpoint(_ path: String) -> URL? {
        let root = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        return URL(string: "\(root)/\(path)")
    }

    private func load(_ url: URL) async throws -> Data {
        try await load(URLRequest(url: url))
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw KampScoutError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw KampScoutError.invalidResponse
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw KampScoutError.httpStatus(http.statusCode, message: errorMessage(in: data))
        }
        return data
    }

    private func errorMessage(in data: Data) -> String? {
        guard let body = try? JSONDecoder().decode(APIMessage.self, from: data) else {
            return nil
        }
        if let message = body.message, !message.isEmpty {
            return message
        }
        if let error = body.error, !error.isEmpty {
            return error
        }
        return body.errors?.compactMap(\.msg).first { !$0.isEmpty }
    }

    private func decodeCampsites(_ data: Data) throws -> [Campsite] {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(RecordEnvelope<Campsite>.self, from: data),
           envelope.didContainRecords
        {
            return envelope.records
        }
        if let list = try? decoder.decode([Campsite].self, from: data) {
            return list
        }
        throw KampScoutError.decoding("Campsite payload was not a RECDATA list or an array.")
    }
}

struct RecordEnvelope<Item: Decodable>: Decodable {
    let records: [Item]
    let totalCount: Int?
    let didContainRecords: Bool

    private enum CodingKeys: String, CodingKey {
        case records = "RECDATA"
        case metadata = "METADATA"
    }

    private enum MetadataKeys: String, CodingKey {
        case results = "RESULTS"
    }

    private enum ResultsKeys: String, CodingKey {
        case total = "TOTAL_COUNT"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        didContainRecords = container.contains(.records)
        records = try container.decodeIfPresent([Item].self, forKey: .records) ?? []
        var decodedTotal: Int?
        if let metadata = try? container.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata),
           let results = try? metadata.nestedContainer(keyedBy: ResultsKeys.self, forKey: .results)
        {
            if let intTotal = try? results.decode(Int.self, forKey: .total) {
                decodedTotal = intTotal
            } else if let stringTotal = try? results.decode(String.self, forKey: .total) {
                decodedTotal = Int(stringTotal)
            }
        }
        totalCount = decodedTotal
    }
}

private struct APIMessage: Decodable {
    let message: String?
    let error: String?
    let errors: [ValidationMessage]?

    struct ValidationMessage: Decodable {
        let msg: String?
    }
}

private struct AlertResult: Decodable {
    let message: String?
}

private struct NominatimPlace: Decodable {
    let displayName: String?
    let lat: String?
    let lon: String?

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case lat
        case lon
        case address
    }

    let address: Address?

    struct Address: Decodable {
        let state: String?
        let region: String?

        enum CodingKeys: String, CodingKey {
            case state
            case region = "ISO3166-2-lvl4"
        }
    }

    var suggestion: PlaceSuggestion? {
        guard let displayName, !displayName.isEmpty,
              let lat, let latitude = Double(lat),
              let lon, let longitude = Double(lon)
        else {
            return nil
        }
        let stateCode = address.flatMap { item in
            if let region = item.region, let code = USState.code(forISORegion: region) {
                return code
            }
            if let state = item.state {
                return USState.code(forStateName: state)
            }
            return nil
        }
        return PlaceSuggestion(
            id: "\(displayName)|\(lat),\(lon)",
            name: displayName,
            latitude: latitude,
            longitude: longitude,
            stateCode: stateCode
        )
    }
}

private struct SavedAlertPage: Decodable {
    let reservations: [SavedAlert]
}

private struct MonitoringBody: Encodable {
    let active: Bool
}

private struct BatchMonitoringBody: Encodable {
    let email: String
    let active: Bool
    let ids: [Int]?

    enum CodingKeys: String, CodingKey {
        case email
        case active
        case ids
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(email, forKey: .email)
        try container.encode(active, forKey: .active)
        if let ids, !ids.isEmpty {
            try container.encode(ids, forKey: .ids)
        }
    }
}

private struct BatchDeleteBody: Encodable {
    let emailAddress: String
    let ids: [Int]

    enum CodingKeys: String, CodingKey {
        case emailAddress = "email_address"
        case ids
    }
}
