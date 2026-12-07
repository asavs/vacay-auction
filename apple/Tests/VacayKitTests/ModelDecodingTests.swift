import XCTest
@testable import VacayKit

final class ModelDecodingTests: XCTestCase {
    static let roundDetailJSON = """
    {
      "round": { "id": 7, "name": "2027 vacation bid", "year": 2027, "status": "open", "status_label": "Open", "summary": "Up to 2 people off each day",
                 "max_off_per_day": 2, "current_staff_id": 2,
                 "approval": "manager", "show_names": true, "turn_hours": 48,
                 "exceptions": [{ "start_date": "2027-12-24", "end_date": "2027-12-26", "max_off": 0, "label": "Christmas" },
                                { "start_date": "2027-07-01", "end_date": "2027-07-31", "max_off": 1 }],
                 "turn_deadline_at": "2027-03-04T10:00:00Z",
                 "rules": ["Up to 2 people off each day", "Nobody off Dec 24 – Dec 26 (Christmas)"] },
      "queue": [
        { "staff": { "id": 1, "name": "Ann", "email": "ann@example.com", "seniority_rank": 1,
                     "allotment_days": 10, "role": "manager" },
          "state": "approved", "state_label": "Approved", "detail": "2 days", "is_you": false,
          "bid": { "id": 11, "round_id": 7, "staff_id": 1, "dates": [], "date_ranges": [],
                   "status": "approved", "note": null, "submitted_at": "2027-03-01T10:00:00Z",
                   "decided_at": "2027-03-01T12:00:00Z", "late": false } },
        { "staff": { "id": 2, "name": "Bo", "email": "bo@example.com", "seniority_rank": 2,
                     "allotment_days": 3, "role": "staff" },
          "state": "returned", "state_label": "Returned", "detail": "Note: Christmas is full", "is_you": true,
          "bid": { "id": 12, "round_id": 7, "staff_id": 2, "dates": ["2027-12-24"], "date_ranges": ["Fri Dec 24"],
                   "status": "returned", "note": "Christmas is full", "submitted_at": "2027-03-02T10:00:00Z",
                   "decided_at": null, "late": false } },
        { "staff": { "id": 3, "name": "Cy", "email": "cy@example.com", "seniority_rank": 3,
                     "allotment_days": 5, "role": "staff" },
          "state": "skipped", "state_label": "Skipped", "detail": "5 days allotted", "is_you": false, "bid": null },
        { "staff": { "id": 4, "name": "Di", "email": "di@example.com", "seniority_rank": 4,
                     "allotment_days": 5, "role": "staff" },
          "state": "waiting", "state_label": "Waiting", "detail": "5 days allotted", "is_you": false, "bid": null }
      ],
      "calendar": [
        { "date": "2027-07-04", "count": 2, "full": true, "limit": 2, "blocked": false, "names": ["Ann", "Bo"] },
        { "date": "2027-07-05", "count": 1, "full": false, "limit": 2, "blocked": false, "names": ["Ann"] },
        { "date": "2027-12-25", "count": 0, "full": true, "limit": 0, "blocked": true, "names": [] }
      ],
      "viewer": { "staff_id": 2, "is_manager": false, "can_bid": true, "allotment_days": 3,
                  "banner": { "kind": "returned", "tone": "warning", "title": "Returned: Christmas is full",
                              "body": "Adjust your days and submit again." },
                  "prefill_dates": ["2027-12-24"], "approved_dates": [], "approved_ranges": [],
                  "pending_bid_id": null, "pending_ranges": [], "late_bid": false },
      "manager": null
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
        XCTAssertEqual(detail.queue[0].detail, "2 days")
        XCTAssertEqual(detail.queue[1].bid?.dateRanges, ["Fri Dec 24"])
        XCTAssertTrue(detail.queue[1].isYou)
        XCTAssertEqual(detail.queue[1].state, .returned)
        XCTAssertEqual(detail.queue[1].bid?.note, "Christmas is full")
        XCTAssertNil(detail.queue[1].bid?.decidedAt)
        XCTAssertNil(detail.queue[2].bid)
        XCTAssertEqual(detail.calendar[0], CalendarDay(date: DayDate(year: 2027, month: 7, day: 4)!, count: 2, full: true,
                                                       limit: 2, names: ["Ann", "Bo"]))
        XCTAssertTrue(detail.calendar[2].blocked)
        XCTAssertEqual(detail.calendar[2].limit, 0)
        XCTAssertEqual(detail.calendar[2].names, [])
        XCTAssertFalse(detail.queue[1].bid!.late)
    }

    func testDecodesRoundSettings() throws {
        let round = try Self.roundDetail().round
        XCTAssertEqual(round.approval, .manager)
        XCTAssertTrue(round.showNames)
        XCTAssertEqual(round.turnHours, 48)
        XCTAssertEqual(round.turnDeadlineAt, "2027-03-04T10:00:00Z")
        XCTAssertEqual(round.rules.count, 2)
        XCTAssertEqual(round.exceptions, [
            DayLimit(startDate: DayDate("2027-12-24")!, endDate: DayDate("2027-12-26")!, maxOff: 0, label: "Christmas"),
            DayLimit(startDate: DayDate("2027-07-01")!, endDate: DayDate("2027-07-31")!, maxOff: 1),
        ])
    }

    func testDecodesManagerReviewsAndLateBid() throws {
        let json = """
        { "message": "This round is closed. 2 late bids are waiting on you.", "can_open": false,
          "review": { "bid_id": 5, "staff_name": "Cy", "title": "Cy asked for 2 days after being skipped",
                      "dates": ["2027-08-01", "2027-08-02"], "date_ranges": ["Sun Aug 1 – Mon Aug 2"],
                      "submitted_at": "2027-03-01T00:00:00Z", "late": true },
          "reviews": [
            { "bid_id": 5, "staff_name": "Cy", "title": "Cy asked for 2 days after being skipped",
              "dates": ["2027-08-01", "2027-08-02"], "date_ranges": ["Sun Aug 1 – Mon Aug 2"],
              "submitted_at": "2027-03-01T00:00:00Z", "late": true },
            { "bid_id": 6, "staff_name": "Di", "title": "Di asked for 1 day after being skipped",
              "dates": ["2027-09-01"], "date_ranges": ["Wed Sep 1"], "submitted_at": null, "late": true } ],
          "skip_staff_name": null }
        """
        let panel = try APIClient.decoder().decode(ManagerPanel.self, from: Data(json.utf8))
        XCTAssertEqual(panel.reviews.map(\.bidId), [5, 6])
        XCTAssertTrue(panel.reviews.allSatisfy(\.late))
        XCTAssertEqual(panel.review, panel.reviews.first)

        var detail = try Self.roundDetail()
        detail.viewer.lateBid = true
        XCTAssertTrue(detail.viewer.lateBid)
    }

    func testDecodesPendingApprovalAndNullCurrent() throws {
        let json = """
        [{ "id": 1, "name": "Draft", "year": 2027, "status": "draft", "status_label": "Draft", "summary": "Up to 3 people off each day", "max_off_per_day": 3, "current_staff_id": null,
           "approval": "auto", "show_names": false, "turn_hours": null, "exceptions": [], "turn_deadline_at": null, "rules": [] }]
        """
        let rounds = try APIClient.decoder().decode([Round].self, from: Data(json.utf8))
        XCTAssertNil(rounds[0].currentStaffId)
        XCTAssertEqual(rounds[0].approval, .auto)
        XCTAssertNil(rounds[0].turnHours)
        XCTAssertEqual(rounds[0].status, .draft)
        let state = try APIClient.decoder().decode([QueueState].self, from: Data(#"["pending_approval"]"#.utf8))
        XCTAssertEqual(state, [.pendingApproval])
    }

    func testDecodesServerFromBeforeRoundSettings() throws {
        let json = """
        [{ "id": 1, "name": "Old", "year": 2027, "status": "open", "status_label": "Open", "summary": "Up to 2 people off each day", "max_off_per_day": 2, "current_staff_id": 2 }]
        """
        let round = try XCTUnwrap(APIClient.decoder().decode([Round].self, from: Data(json.utf8)).first)
        XCTAssertEqual(round.approval, .manager)
        XCTAssertFalse(round.showNames)
        XCTAssertNil(round.turnHours)
        XCTAssertEqual(round.rules, [])
        let day = try APIClient.decoder().decode(CalendarDay.self, from: Data(#"{"date":"2027-07-04","count":1,"full":false}"#.utf8))
        XCTAssertFalse(day.blocked)
        XCTAssertEqual(day.names, [])
        let panel = try APIClient.decoder().decode(ManagerPanel.self, from: Data("""
        { "message": null, "can_open": false, "skip_staff_name": null,
          "review": { "bid_id": 5, "staff_name": "Cy", "title": "Cy asked for 1 day", "dates": ["2027-08-01"],
                      "date_ranges": ["Sun Aug 1"], "submitted_at": null } }
        """.utf8))
        XCTAssertEqual(panel.reviews.map(\.bidId), [5])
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

    func testDecodesViewer() throws {
        let viewer = try Self.roundDetail().viewer
        XCTAssertTrue(viewer.canBid)
        XCTAssertEqual(viewer.banner?.title, "Returned: Christmas is full")
        XCTAssertEqual(viewer.banner?.tone, "warning")
        XCTAssertEqual(viewer.prefillDates, [DayDate("2027-12-24")!])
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
        XCTAssertFalse(model.isSelectable(DayDate("2027-12-25")!), "blocked day")
        model.toggle(DayDate("2027-12-25")!)
        XCTAssertFalse(model.isSelected(DayDate("2027-12-25")!))
        model.toggle(DayDate("2027-07-05")!)
        model.toggle(DayDate("2027-08-01")!)
        XCTAssertEqual(model.counterText, "3 of 3 selected")
        model.toggle(DayDate("2027-08-02")!) // over allotment: ignored
        XCTAssertEqual(model.selection.count, 3)
        model.toggle(DayDate("2027-08-01")!) // deselect
        XCTAssertEqual(model.selection.count, 2)

        var waiting = detail
        waiting.viewer.canBid = false
        waiting.viewer.prefillDates = []
        let di = detail.queue[3].staff
        let other = RoundDetailViewModel(roundId: 7, me: di, client: APIClient(), detail: waiting)
        XCTAssertFalse(other.canBid)
        other.toggle(DayDate("2027-08-01")!)
        XCTAssertTrue(other.selection.isEmpty)
    }
}
