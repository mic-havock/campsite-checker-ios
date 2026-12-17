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
        let trimmedID = facilityID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw KampScoutError.invalidURL
        }
        let encodedID = trimmedID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmedID
        let root = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        guard let url = URL(string: "\(root)/facilities/\(encodedID)/campsites") else {
            throw KampScoutError.invalidURL
        }
        let data = try await load(url)
        let campsites = try decodeCampsites(data)
        return campsites
            .filter(\.isDisplayable)
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private func load(_ url: URL) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw KampScoutError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw KampScoutError.invalidResponse
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(APIMessage.self, from: data))?.message
            throw KampScoutError.httpStatus(http.statusCode, message: message)
        }
        return data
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
}
