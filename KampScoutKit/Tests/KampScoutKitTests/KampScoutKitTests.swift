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

    func testPlainTextBreaksBeforeHeadings() {
        let text = HTMLText.plainText(from: "food.<h3>Natural Features</h3><p>Next paragraph</p>")
        XCTAssertFalse(text.contains("food.Natural"))
        XCTAssertTrue(text.contains("Natural Features"))
        XCTAssertTrue(text.contains("Next paragraph"))
        XCTAssertFalse(text.contains("<h3>"))
    }

    func testDecodesCampsiteDetailsAndAvailability() throws {
        let campsiteJSON = Data(
            """
            {"CampsiteID":"2714","CampsiteName":"D016","Loop":"D","CampsiteReservable":true,"CampsiteType":"STANDARD NONELECTRIC","FacilityID":232466,
             "ATTRIBUTES":[{"AttributeName":"Max Num of People","AttributeValue":"6"}],
             "PERMITTEDEQUIPMENT":[{"EquipmentName":"CARAVAN/CAMPER VAN","MaxLength":20}],
             "ENTITYMEDIA":[{"URL":"https://cdn.recreation.gov/public/site.webp","Title":"Drive Way","IsPrimary":true}]}
            """.utf8
        )
        let campsite = try JSONDecoder().decode(Campsite.self, from: campsiteJSON)
        XCTAssertEqual(campsite.detailSubtitle, "Standard Nonelectric · Reservable")
        XCTAssertEqual(campsite.attributes.first?.value, "6")
        XCTAssertEqual(campsite.permittedEquipment.first?.label, "Caravan/Camper Van (max 20 ft)")
        XCTAssertEqual(campsite.gallery.first?.title, "Drive Way")

        let availabilityJSON = Data(
            """
            {"availability":{"availabilities":{
              "2027-06-04T00:00:00Z":"Open",
              "2027-06-05T00:00:00Z":"Reserved",
              "2027-06-06T00:00:00Z":"NYR",
              "2027-06-07T00:00:00Z":"Checkout"
            }}}
            """.utf8
        )
        let availability = try JSONDecoder().decode(CampsiteAvailability.self, from: availabilityJSON)
        let juneFourth = try XCTUnwrap(CalendarDay.parse(availabilityKey: "2027-06-04T00:00:00Z"))
        XCTAssertEqual(juneFourth, CalendarDay(year: 2027, month: 6, day: 4))
        XCTAssertEqual(availability.days[juneFourth], "Open")
        XCTAssertFalse(SiteAvailability.category(for: "Open").isAlertable)
        XCTAssertTrue(SiteAvailability.category(for: "Reserved").isAlertable)
        XCTAssertTrue(SiteAvailability.category(for: "NYR").isAlertable)
        XCTAssertTrue(SiteAvailability.category(for: "Checkout").isAlertable)
        let month = try XCTUnwrap(availability.months().first)
        XCTAssertEqual(month.title, "June 2027")
        XCTAssertEqual(month.status(on: 5), "Reserved")
        XCTAssertEqual(month.dayCount, 30)
    }

    func testCreateAvailabilityAlertPostsTheWebsitePayload() throws {
        let alert = AvailabilityAlert(
            name: "Ada",
            email: "ada@example.com",
            campsiteID: "2714",
            campsiteName: "COUGAR ROCK CAMPGROUND",
            facilityID: "232466",
            campsiteNumber: "D016",
            startDate: "2027-06-05",
            endDate: "2027-06-06"
        )
        struct AlertBody: Decodable {
            let emailAddress: String
            let campsiteID: String
            let facilityID: String
            let startDate: String
            let monitoringActive: Bool
            let attemptsMade: Int

            enum CodingKeys: String, CodingKey {
                case emailAddress = "email_address"
                case campsiteID = "campsite_id"
                case facilityID = "facility_id"
                case startDate = "reservation_start_date"
                case monitoringActive = "monitoring_active"
                case attemptsMade = "attempts_made"
            }
        }
        let body = try JSONDecoder().decode(AlertBody.self, from: alert.jsonBody())
        XCTAssertEqual(body.emailAddress, "ada@example.com")
        XCTAssertEqual(body.campsiteID, "2714")
        XCTAssertEqual(body.facilityID, "232466")
        XCTAssertEqual(body.startDate, "2027-06-05")
        XCTAssertEqual(body.monitoringActive, true)
        XCTAssertEqual(body.attemptsMade, 0)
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
