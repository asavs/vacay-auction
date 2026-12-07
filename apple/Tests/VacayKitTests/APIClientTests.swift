import XCTest
@testable import VacayKit

/// Intercepts every request made by a session configured with it.
final class StubURLProtocol: URLProtocol {
    struct Captured {
        var request: URLRequest
        var body: Data?
    }

    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var captured: [Captured] = []

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLSession moves httpBody into a stream before it reaches the protocol.
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
            stream.close()
            body = data
        }
        Self.captured.append(Captured(request: request, body: body))
        let (status, data) = Self.handler?(request) ?? (200, Data("{}".utf8))
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class APIClientTests: XCTestCase {
    let base = URL(string: "http://localhost:8080")!

    override func setUp() {
        StubURLProtocol.handler = nil
        StubURLProtocol.captured = []
    }

    private func json(_ data: Data?) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data)) as? [String: Any])
    }

    func testStaffListNeedsNoAuthHeader() throws {
        let request = try APIClient(baseURL: base).makeRequest(API.listStaff())
        XCTAssertEqual(request.url?.absoluteString, "http://localhost:8080/api/staff")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.value(forHTTPHeaderField: "X-Staff-Id"))
    }

    func testAuthenticatedCallsRequireStaffId() throws {
        XCTAssertThrowsError(try APIClient(baseURL: base).makeRequest(API.listRounds())) {
            XCTAssertEqual($0 as? APIError, .notSignedIn)
        }
        let request = try APIClient(baseURL: base, staffId: 5).makeRequest(API.me())
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Staff-Id"), "5")
        XCTAssertEqual(request.url?.path, "/api/me")
    }

    func testRequestPathsAndMethods() throws {
        let client = APIClient(baseURL: base, staffId: 1)
        let cases: [(URLRequest, String, String)] = [
            (try client.makeRequest(API.round(3)), "GET", "/api/rounds/3"),
            (try client.makeRequest(API.openRound(3)), "POST", "/api/rounds/3/open"),
            (try client.makeRequest(API.skipCurrent(roundId: 3)), "POST", "/api/rounds/3/skip"),
            (try client.makeRequest(API.approveBid(9)), "POST", "/api/bids/9/approve"),
            (try client.makeRequest(API.returnBid(9, note: "x")), "POST", "/api/bids/9/return"),
            (try client.makeRequest(API.submitBid(roundId: 3, dates: [])), "POST", "/api/rounds/3/bids"),
            (try client.makeRequest(API.updateRound(3, RoundUpdate(name: "x"))), "PUT", "/api/rounds/3"),
        ]
        for (request, method, path) in cases {
            XCTAssertEqual(request.httpMethod, method, path)
            XCTAssertEqual(request.url?.path, path)
        }
    }

    func testBaseURLWithPathPrefix() throws {
        let client = APIClient(baseURL: URL(string: "http://example.test/vacay/")!, staffId: 1)
        XCTAssertEqual(try client.makeRequest(API.listRounds()).url?.absoluteString,
                       "http://example.test/vacay/api/rounds")
    }

    func testSnakeCaseRequestBodies() throws {
        let client = APIClient(baseURL: base, staffId: 1)
        let round = try client.makeRequest(API.createRound(NewRound(name: "2027", year: 2027, maxOffPerDay: 2)))
        XCTAssertEqual(round.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let roundBody = try json(round.httpBody)
        XCTAssertEqual(roundBody["max_off_per_day"] as? Int, 2)
        XCTAssertEqual(roundBody["year"] as? Int, 2027)

        let staff = try client.makeRequest(API.createStaff(NewStaff(
            name: "Ed", email: "ed@example.com", seniorityRank: 4, allotmentDays: 12, role: .staff)))
        let staffBody = try json(staff.httpBody)
        XCTAssertEqual(staffBody["seniority_rank"] as? Int, 4)
        XCTAssertEqual(staffBody["allotment_days"] as? Int, 12)
        XCTAssertEqual(staffBody["role"] as? String, "staff")
    }

    func testNewRoundCarriesSettings() throws {
        var form = RoundSettingsForm(year: 2027)
        form.approval = .auto
        form.showNames = true
        form.addException(DayLimit(startDate: DayDate("2027-12-24")!, endDate: DayDate("2027-12-26")!, maxOff: 0, label: "Christmas"))
        form.addException(DayLimit(startDate: DayDate("2027-07-01")!, endDate: DayDate("2027-07-31")!, maxOff: 1))
        let body = try json(API.createRound(form.newRound).body)
        XCTAssertEqual(body["name"] as? String, "2027 vacation bid")
        XCTAssertEqual(body["approval"] as? String, "auto")
        XCTAssertEqual(body["show_names"] as? Bool, true)
        XCTAssertEqual(body["turn_hours"] as? Int, 48)
        let exceptions = try XCTUnwrap(body["exceptions"] as? [[String: Any]])
        XCTAssertEqual(exceptions.map { $0["start_date"] as? String }, ["2027-07-01", "2027-12-24"], "sorted by start")
        XCTAssertEqual(exceptions[1]["end_date"] as? String, "2027-12-26")
        XCTAssertEqual(exceptions[1]["max_off"] as? Int, 0)
        XCTAssertEqual(exceptions[1]["label"] as? String, "Christmas")
        XCTAssertNil(exceptions[0]["label"], "no label: left out")

        form.limitTurns = false
        let noLimit = try json(API.createRound(form.newRound).body)
        XCTAssertNil(noLimit["turn_hours"], "omitted means no limit on create")
    }

    func testUpdateRoundBodyIsPartialAndSendsExplicitNull() throws {
        let partial = try XCTUnwrap(API.updateRound(3, RoundUpdate(showNames: true)).body)
        XCTAssertEqual(String(decoding: partial, as: UTF8.self), #"{"show_names":true}"#)

        let off = try XCTUnwrap(API.updateRound(3, RoundUpdate(turnHours: .some(nil))).body)
        XCTAssertEqual(String(decoding: off, as: UTF8.self), #"{"turn_hours":null}"#)

        let set = try XCTUnwrap(API.updateRound(3, RoundUpdate(turnHours: 24, exceptions: [])).body)
        XCTAssertEqual(String(decoding: set, as: UTF8.self), #"{"exceptions":[],"turn_hours":24}"#)

        let round = Round(id: 3, name: "Bid", year: 2027, status: .draft, maxOffPerDay: 2, currentStaffId: nil,
                          approval: .auto, showNames: true, turnHours: 72,
                          exceptions: [DayLimit(startDate: DayDate("2027-12-25")!, endDate: DayDate("2027-12-25")!, maxOff: 0)])
        var form = RoundSettingsForm(round: round)
        XCTAssertTrue(form.limitTurns)
        XCTAssertEqual(form.turnHours, 72)
        form.limitTurns = false
        let body = try json(API.updateRound(3, form.update).body)
        XCTAssertTrue(body["turn_hours"] is NSNull, "the limit is turned off with an explicit null")
        XCTAssertEqual(body["max_off_per_day"] as? Int, 2)
        XCTAssertEqual(body["approval"] as? String, "auto")
        XCTAssertEqual((body["exceptions"] as? [[String: Any]])?.count, 1)
    }

    func testSubmitBidRoundTripThroughStub() async throws {
        StubURLProtocol.handler = { _ in
            (200, Data("""
            { "id": 40, "round_id": 3, "staff_id": 2, "dates": ["2027-01-02", "2027-03-04"], "date_ranges": ["Sat Jan 2", "Thu Mar 4"],
              "status": "pending", "note": null, "submitted_at": "2027-01-01T00:00:00Z", "decided_at": null, "late": false }
            """.utf8))
        }
        let client = APIClient(baseURL: base, staffId: 2, session: StubURLProtocol.session())
        let dates = [DayDate("2027-03-04")!, DayDate("2027-01-02")!]
        let bid = try await client.send(API.submitBid(roundId: 3, dates: dates))
        XCTAssertEqual(bid.id, 40)
        XCTAssertEqual(bid.status, .pending)

        let captured = try XCTUnwrap(StubURLProtocol.captured.first)
        XCTAssertEqual(captured.request.httpMethod, "POST")
        XCTAssertEqual(captured.request.url?.absoluteString, "http://localhost:8080/api/rounds/3/bids")
        XCTAssertEqual(captured.request.value(forHTTPHeaderField: "X-Staff-Id"), "2")
        let body = try json(captured.body)
        XCTAssertEqual(body["dates"] as? [String], ["2027-01-02", "2027-03-04"], "sorted YYYY-MM-DD strings")
    }

    func testReturnBidSendsNote() async throws {
        StubURLProtocol.handler = { _ in (200, Data(ModelDecodingTests.roundDetailJSON.utf8)) }
        let client = APIClient(baseURL: base, staffId: 1, session: StubURLProtocol.session())
        let detail = try await client.send(API.returnBid(12, note: "Too many in July"))
        XCTAssertEqual(detail.round.id, 7)
        let body = try json(StubURLProtocol.captured.first?.body)
        XCTAssertEqual(body["note"] as? String, "Too many in July")
    }

    func testServerErrorMessageIsSurfaced() async throws {
        StubURLProtocol.handler = { _ in (409, Data(#"{"error":"It is not your turn"}"#.utf8)) }
        let client = APIClient(baseURL: base, staffId: 4, session: StubURLProtocol.session())
        do {
            _ = try await client.send(API.submitBid(roundId: 3, dates: [DayDate("2027-01-02")!]))
            XCTFail("expected error")
        } catch let error as APIError {
            XCTAssertEqual(error, .server(status: 409, message: "It is not your turn"))
            XCTAssertEqual(error.localizedDescription, "It is not your turn")
        }
    }

    func testNonJSONErrorFallsBackToStatus() async throws {
        StubURLProtocol.handler = { _ in (500, Data()) }
        let client = APIClient(baseURL: base, session: StubURLProtocol.session())
        do {
            _ = try await client.send(API.listStaff())
            XCTFail("expected error")
        } catch let APIError.server(status, message) {
            XCTAssertEqual(status, 500)
            XCTAssertTrue(message.hasPrefix("HTTP 500"), message)
        }
    }

    @MainActor
    func testSessionStoreRemembersUser() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "vacay-tests-\(UUID().uuidString)"))
        StubURLProtocol.handler = { request in
            // Restoring a remembered profile signs in, which asks GET /api/me.
            if request.url?.path.hasSuffix("/api/me") == true {
                return (200, Data("""
                { "id": 2, "name": "Bo", "email": "bo@example.com", "seniority_rank": 2, "allotment_days": 3, "role": "staff" }
                """.utf8))
            }
            return (200, Data("""
            [{ "id": 2, "name": "Bo", "email": "bo@example.com", "seniority_rank": 2, "allotment_days": 3, "role": "staff" },
             { "id": 1, "name": "Ann", "email": "ann@example.com", "seniority_rank": 1, "allotment_days": 10, "role": "manager" }]
            """.utf8))
        }
        let store = SessionStore(defaults: defaults, urlSession: StubURLProtocol.session())
        await store.loadStaff()
        XCTAssertEqual(store.staffList.map(\.id), [1, 2], "sorted by seniority")
        XCTAssertNil(store.currentUser)
        store.select(store.staffList[1])

        let relaunched = SessionStore(defaults: defaults, urlSession: StubURLProtocol.session())
        await relaunched.loadStaff()
        XCTAssertEqual(relaunched.currentUser?.id, 2)
        XCTAssertEqual(relaunched.client.staffId, 2)
        relaunched.switchUser()
        XCTAssertNil(relaunched.rememberedStaffId)
    }

    @MainActor
    func testManagerPasscodeIsSentAndAskedFor() async throws {
        StubURLProtocol.handler = { _ in
            (200, Data(#"{ "id": 1, "name": "Ann", "email": "ann@example.com", "seniority_rank": 0, "allotment_days": 0, "role": "manager" }"#.utf8))
        }
        let client = APIClient(baseURL: base, staffId: 1, passcode: "hunter2", session: StubURLProtocol.session())
        _ = try await client.send(API.me())
        XCTAssertEqual(StubURLProtocol.captured.last?.request.value(forHTTPHeaderField: APIClient.passcodeHeader), "hunter2")

        XCTAssertTrue(APIError.server(status: 401, message: "manager passcode required").isPasscodeRequired)
        XCTAssertFalse(APIError.server(status: 401, message: "unknown staff id").isPasscodeRequired)
    }

    @MainActor
    func testSignInAsksForAPasscodeWhenTheServerDoes() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "vacay-tests-\(UUID().uuidString)"))
        StubURLProtocol.handler = { _ in (401, Data(#"{"error":"manager passcode required"}"#.utf8)) }
        let store = SessionStore(defaults: defaults, urlSession: StubURLProtocol.session())
        let manager = Staff(id: 1, name: "Ann", email: "ann@example.com", seniorityRank: 0, allotmentDays: 0, role: .manager)
        do {
            try await store.signIn(manager)
            XCTFail("expected the passcode prompt")
        } catch let error as APIError {
            XCTAssertTrue(error.isPasscodeRequired)
        }
        XCTAssertNil(store.currentUser)

        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: APIClient.passcodeHeader), "hunter2")
            return (200, Data(#"{ "id": 1, "name": "Ann", "email": "ann@example.com", "seniority_rank": 0, "allotment_days": 0, "role": "manager" }"#.utf8))
        }
        try await store.signIn(manager, passcode: "hunter2")
        XCTAssertEqual(store.currentUser?.id, 1)
    }
}
