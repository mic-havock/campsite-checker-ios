import Foundation
#if canImport(FoundationNetworking)
@preconcurrency import FoundationNetworking
#endif
import XCTest
@testable import KampScoutKit

final class KampScoutKitTests: XCTestCase {
    func testDecodesFacilitySearchFixture() throws {
        let data = try fixtureData("facility-search.json")
        let page = try JSONDecoder().decode(RecordEnvelope<Facility>.self, from: data)
        XCTAssertEqual(page.totalCount, 2)
        XCTAssertEqual(page.records.count, 2)
        let first = try XCTUnwrap(page.records.first)
        XCTAssertEqual(first.id, "232466")
        XCTAssertEqual(first.name, "COUGAR ROCK CAMPGROUND")
        XCTAssertEqual(first.phone, "360-569-6626")
        XCTAssertEqual(first.reservable, true)
        XCTAssertEqual(first.primaryImageURL?.absoluteString, "https://cdn.recreation.gov/public/images/cougar.webp")
        XCTAssertTrue(first.plainDescription.contains("Cougar Rock Campground"))
        XCTAssertFalse(first.plainDescription.contains("<p>"))
        let second = page.records[1]
        XCTAssertEqual(second.id, "232510")
        XCTAssertEqual(second.reservable, true)
    }

    func testSearchURLSwapsCoordinatesToMatchTheWebsite() throws {
        let base = try XCTUnwrap(KampScoutClient.makeBaseURL(from: "https://api.kampscout.com/api/"))
        let request = FacilitySearchRequest(
            keyword: "Cougar Rock",
            stateCode: "WA",
            latitude: 46.7672222,
            longitude: -121.7944444,
            radiusMiles: 25,
            limit: 80,
            offset: -3
        )
        let url = try XCTUnwrap(request.url(relativeTo: base))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }
        XCTAssertEqual(url.path, "/api/facilities")
        XCTAssertEqual(value("query"), "Cougar Rock")
        XCTAssertEqual(value("state"), "WA")
        XCTAssertEqual(value("limit"), "50")
        XCTAssertEqual(value("offset"), "0")
        XCTAssertEqual(value("sort"), "ID")
        XCTAssertEqual(value("latitude"), "-121.7944444")
        XCTAssertEqual(value("longitude"), "46.7672222")
        XCTAssertEqual(value("radius"), "25.0")
    }

    func testSearchFacilitiesReadsFixtureAndSurfacesServerMessage() async throws {
        let fixture = try fixtureData("facility-search.json")
        let session = session { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/facilities") {
                return (200, fixture)
            }
            return (500, Data("{\"message\":\"Error fetching facilities\"}".utf8))
        }
        let base = try XCTUnwrap(URL(string: "https://api.kampscout.com/api"))
        let client = KampScoutClient(baseURL: base, session: session)
        let page = try await client.searchFacilities(
            FacilitySearchRequest(keyword: "Cougar Rock", stateCode: "WA")
        )
        XCTAssertEqual(page.totalCount, 2)
        XCTAssertEqual(page.facilities.map(\.name), [
            "COUGAR ROCK CAMPGROUND",
            "COUGAR ROCK GROUP CAMPGROUND",
        ])

        FixtureURLProtocol.handler = { _ in
            (500, Data("{\"message\":\"Error fetching facilities\"}".utf8))
        }
        do {
            _ = try await client.searchFacilities(FacilitySearchRequest(keyword: "Nope"))
            XCTFail("Expected an HTTP error")
        } catch let error as KampScoutError {
            XCTAssertEqual(error, .httpStatus(500, message: "Error fetching facilities"))
            XCTAssertEqual(error.userMessage, "Error fetching facilities")
        }
    }

    func testCampsitesDropsPlaceholderRowsAndSortsByName() async throws {
        let payload = Data(
            """
            {"RECDATA":[
              {"CampsiteID":"2","CampsiteName":"Don't Use","Loop":"A","CampsiteReservable":false},
              {"CampsiteID":"3","CampsiteName":"B12","Loop":"B","FacilityID":"232466","CampsiteReservable":true},
              {"CampsiteID":"1","CampsiteName":"A01","Loop":"","CampsiteReservable":"Y"}
            ]}
            """.utf8
        )
        let session = session { _ in (200, payload) }
        let base = try XCTUnwrap(URL(string: "http://127.0.0.1:3000/api"))
        let client = KampScoutClient(baseURL: base, session: session)
        let campsites = try await client.campsites(facilityID: "232466")
        XCTAssertEqual(campsites.map(\.name), ["A01", "B12"])
        XCTAssertEqual(campsites[0].listTitle, "A01")
        XCTAssertEqual(campsites[1].listTitle, "B12 - B")
        XCTAssertEqual(campsites[1].facilityID, "232466")
    }

    func testRejectsBaseURLWithoutAHost() {
        XCTAssertNil(KampScoutClient.makeBaseURL(from: "not a url"))
        XCTAssertNil(KampScoutClient.makeBaseURL(from: "ftp://api.kampscout.com/api"))
        XCTAssertEqual(
            KampScoutClient.makeBaseURL(from: " https://api.kampscout.com/api/ ")?.absoluteString,
            "https://api.kampscout.com/api"
        )
    }

    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    private func session(
        handler: @escaping (URLRequest) throws -> (Int, Data)
    ) -> URLSession {
        FixtureURLProtocol.handler = handler
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    /// Tests assign this before each request. URLProtocol has no instance hook for it.
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (status, data) = try handler(request)
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: status,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                  )
            else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
