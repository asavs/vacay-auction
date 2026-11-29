import XCTest
@testable import VacayKit

final class ModelDecodingTests: XCTestCase {
    static let roundDetailJSON = """
    {
      "round": { "id": 7, "name": "2027 vacation bid", "year": 2027, "status": "open",
                 "max_off_per_day": 2, "current_staff_id": 2 },
      "queue": [
        { "staff": { "id": 1, "name": "Ann", "email": "ann@example.com", "seniority_rank": 1,
                     "allotment_days": 10, "role": "manager" },
          "state": "approved",
          "bid": { "id": 11, "round_id": 7, "staff_id": 1, "dates": ["2027-07-04", "2027-07-05"],
                   "status": "approved", "note": null, "submitted_at": "2027-03-01T10:00:00Z",
                   "decided_at": "2027-03-01T12:00:00Z" } },
        { "staff": { "id": 2, "name": "Bo", "email": "bo@example.com", "seniority_rank": 2,
                     "allotment_days": 3, "role": "staff" },
          "state": "returned",
          "bid": { "id": 12, "round_id": 7, "staff_id": 2, "dates": ["2027-12-24"],
                   "status": "returned", "note": "Christmas is full", "submitted_at": "2027-03-02T10:00:00Z",
                   "decided_at": null } },
        { "staff": { "id": 3, "name": "Cy", "email": "cy@example.com", "seniority_rank": 3,
                     "allotment_days": 5, "role": "staff" },
          "state": "skipped", "bid": null },
        { "staff": { "id": 4, "name": "Di", "email": "di@example.com", "seniority_rank": 4,
                     "allotment_days": 5, "role": "staff" },
          "state": "waiting", "bid": null }
      ],
      "calendar": [
        { "date": "2027-07-04", "count": 2, "full": true },
        { "date": "2027-07-05", "count": 1, "full": false }
      ]
    }
    """

    static func roundDetail() throws -> RoundDetail {
        try APIClient.decoder().decode(RoundDetail.self, from: Data(roundDetailJSON.utf8))
    }

    func testDecodesRoundDetail() throws {
        let detail = try Self.roundDetail()
        XCTAssertEqual(detail.round.maxOffPerDay, 2)
        XCTAssertEqual(detail.round.currentStaffId, 2)
        XCTAssertEqual(detail.round.status, .open)
        XCTAssertEqual(detail.queue.count, 4)
        XCTAssertEqual(detail.queue[0].staff.role, .manager)
        XCTAssertEqual(detail.queue[0].staff.seniorityRank, 1)
        XCTAssertEqual(detail.queue[0].bid?.dates, [DayDate("2027-07-04")!, DayDate("2027-07-05")!])
        XCTAssertEqual(detail.queue[1].state, .returned)
        XCTAssertEqual(detail.queue[1].bid?.note, "Christmas is full")
        XCTAssertNil(detail.queue[1].bid?.decidedAt)
        XCTAssertNil(detail.queue[2].bid)
        XCTAssertEqual(detail.calendar[0], CalendarDay(date: DayDate(year: 2027, month: 7, day: 4)!, count: 2, full: true))
    }

    func testDecodesPendingApprovalAndNullCurrent() throws {
        let json = """
        [{ "id": 1, "name": "Draft", "year": 2027, "status": "draft", "max_off_per_day": 3, "current_staff_id": null }]
        """
        let rounds = try APIClient.decoder().decode([Round].self, from: Data(json.utf8))
        XCTAssertNil(rounds[0].currentStaffId)
        XCTAssertEqual(rounds[0].status, .draft)
        let state = try APIClient.decoder().decode([QueueState].self, from: Data(#"["pending_approval"]"#.utf8))
        XCTAssertEqual(state, [.pendingApproval])
    }

    func testDayDateParsingAndCalendarMath() throws {
        XCTAssertNil(DayDate("2027-02-29"))
        XCTAssertNotNil(DayDate("2028-02-29"))
        XCTAssertNil(DayDate("2027-7-4"))
        XCTAssertNil(DayDate("2027-07-04T00:00:00Z"))
        XCTAssertEqual(DayDate("2027-07-04")?.string, "2027-07-04")
        XCTAssertEqual(DayDate("2027-07-04")?.weekday, 0) // Sunday
        XCTAssertEqual(DayDate("2026-11-28")?.weekday, 6) // Saturday
        XCTAssertEqual(MonthGrid(year: 2027, month: 2).days.count, 28)
        XCTAssertEqual(MonthGrid(year: 2027, month: 1).leadingBlanks, 5) // Jan 1 2027 is a Friday
        XCTAssertTrue(DayDate("2027-01-31")! < DayDate("2027-02-01")!)
        XCTAssertThrowsError(try JSONDecoder().decode([DayDate].self, from: Data(#"["nope"]"#.utf8)))
    }

    func testStatusBanners() throws {
        let detail = try Self.roundDetail()
        XCTAssertEqual(StatusBanner.make(for: 1, in: detail), .approved)
        XCTAssertEqual(StatusBanner.make(for: 2, in: detail), .returned(note: "Christmas is full"))
        XCTAssertEqual(StatusBanner.make(for: 2, in: detail).text, "Returned: Christmas is full")
        XCTAssertEqual(StatusBanner.make(for: 3, in: detail), .skipped)
        // Di: Ann approved and Cy skipped don't count; Bo is still ahead.
        XCTAssertEqual(StatusBanner.make(for: 4, in: detail), .peopleAhead(1))
        XCTAssertEqual(StatusBanner.make(for: 99, in: detail), .notInQueue)
        XCTAssertEqual(StatusBanner.peopleAhead(3).text, "3 people ahead of you")
    }

    @MainActor
    func testBidSelectionRules() throws {
        let detail = try Self.roundDetail()
        let bo = detail.queue[1].staff
        let model = RoundDetailViewModel(roundId: 7, me: bo, client: APIClient(), detail: detail)
        XCTAssertTrue(model.canBid)
        // Returned bid pre-fills the selection.
        XCTAssertEqual(model.selection, [DayDate("2027-12-24")!])
        XCTAssertFalse(model.isSelectable(DayDate("2027-07-04")!), "full day")
        model.toggle(DayDate("2027-07-05")!)
        model.toggle(DayDate("2027-08-01")!)
        XCTAssertEqual(model.counterText, "3 of 3 days")
        model.toggle(DayDate("2027-08-02")!) // over allotment: ignored
        XCTAssertEqual(model.selection.count, 3)
        model.toggle(DayDate("2027-08-01")!) // deselect
        XCTAssertEqual(model.selection.count, 2)

        let di = detail.queue[3].staff
        let other = RoundDetailViewModel(roundId: 7, me: di, client: APIClient(), detail: detail)
        XCTAssertFalse(other.canBid)
        other.toggle(DayDate("2027-08-01")!)
        XCTAssertTrue(other.selection.isEmpty)
    }
}
