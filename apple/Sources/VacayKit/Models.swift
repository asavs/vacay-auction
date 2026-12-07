import Foundation

// Wire models. JSON keys are snake_case; the client's coders use
// convertFromSnakeCase / convertToSnakeCase so Swift names stay camelCase.

public enum Role: String, Codable, Sendable, CaseIterable {
    case manager
    case staff
}

public struct Staff: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var name: String
    public var email: String
    /// 1 = most senior.
    public var seniorityRank: Int
    public var allotmentDays: Int
    public var role: Role

    public init(id: Int, name: String, email: String, seniorityRank: Int, allotmentDays: Int, role: Role) {
        self.id = id
        self.name = name
        self.email = email
        self.seniorityRank = seniorityRank
        self.allotmentDays = allotmentDays
        self.role = role
    }

    public var isManager: Bool { role == .manager }
}

public enum RoundStatus: String, Codable, Sendable {
    case draft
    case open
    case closed
}

public struct VacationYear: Identifiable, Codable, Sendable {
    public let id: Int
    public let year: Int
}

public struct YearHome: Codable, Sendable {
    public let years: [VacationYear]
    public let homeId: Int?
    public let nextYear: Int?
}

public struct Round: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var name: String
    public var year: Int
    public var status: RoundStatus
    /// Display text for `status`, worded by the backend.
    public var statusLabel: String
    /// One plain sentence about the round's rule, worded by the backend.
    public var summary: String
    public var maxOffPerDay: Int
    public var currentStaffId: Int?
    public var approval: Approval
    /// When true, staff see who is off on which days, not just how many.
    public var showNames: Bool
    /// Hours each person gets for their turn; nil means no time limit.
    public var turnHours: Int?
    /// Days whose limit differs from `maxOffPerDay`, by start date. Ranges never overlap.
    public var exceptions: [DayLimit]
    /// When the current person's clock runs out (UTC), kept as an opaque string.
    public var turnDeadlineAt: String?
    /// The round's rules as short sentences, worded by the backend. List them as they are.
    public var rules: [String]

    public init(id: Int, name: String, year: Int, status: RoundStatus, statusLabel: String = "", summary: String = "",
                maxOffPerDay: Int, currentStaffId: Int?, approval: Approval = .manager, showNames: Bool = false,
                turnHours: Int? = nil, exceptions: [DayLimit] = [], turnDeadlineAt: String? = nil, rules: [String] = []) {
        self.statusLabel = statusLabel
        self.summary = summary
        self.id = id
        self.name = name
        self.year = year
        self.status = status
        self.maxOffPerDay = maxOffPerDay
        self.currentStaffId = currentStaffId
        self.approval = approval
        self.showNames = showNames
        self.turnHours = turnHours
        self.exceptions = exceptions
        self.turnDeadlineAt = turnDeadlineAt
        self.rules = rules
    }
}

/// Who approves bids in a round.
public enum Approval: String, Codable, Sendable, CaseIterable {
    /// The manager reviews each bid.
    case manager
    /// A valid bid is approved as soon as it is submitted.
    case auto
}

/// A different daily limit for a run of days. `maxOff` 0 means nobody may be off.
public struct DayLimit: Hashable, Codable, Sendable {
    /// Inclusive.
    public var startDate: DayDate
    /// Inclusive.
    public var endDate: DayDate
    public var maxOff: Int
    public var label: String?

    public init(startDate: DayDate, endDate: DayDate, maxOff: Int, label: String? = nil) {
        self.startDate = startDate
        self.endDate = endDate
        self.maxOff = maxOff
        self.label = label
    }
}

public enum BidStatus: String, Codable, Sendable {
    case pending
    case approved
    case returned
    case skipped
}

public struct Bid: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var roundId: Int
    public var staffId: Int
    /// Empty for other people's bids unless you are the manager.
    public var dates: [DayDate]
    /// `dates` as readable runs, e.g. "Mon Jul 5 – Wed Jul 7".
    public var dateRanges: [String]
    public var status: BidStatus
    public var note: String?
    /// Timestamps are kept as opaque strings; the UI only displays them.
    public var submittedAt: String?
    public var decidedAt: String?
    /// Sent by someone after they were skipped. Late bids never move the queue.
    public var late: Bool
}

public enum QueueState: String, Codable, Sendable {
    case waiting
    case current
    case pendingApproval = "pending_approval"
    case returned
    case approved
    case skipped
}

public struct QueueEntry: Hashable, Codable, Sendable, Identifiable {
    public var staff: Staff
    public var state: QueueState
    public var stateLabel: String
    /// Line under the name, already filtered for whoever is signed in.
    public var detail: String
    public var isYou: Bool
    public var bid: Bid?

    public var id: Int { staff.id }
}

public struct CalendarDay: Hashable, Codable, Sendable, Identifiable {
    public var id: DayDate { date }
    public var date: DayDate
    public var count: Int
    /// No more people can be off: the count has reached the limit, or the day is blocked.
    public var full: Bool
    /// How many people may be off this day.
    public var limit: Int
    /// Nobody may be off this day (limit 0). `full` is also true.
    public var blocked: Bool
    /// Who is off, by seniority. Empty unless this viewer may see names.
    public var names: [String]

    public init(date: DayDate, count: Int, full: Bool, limit: Int, blocked: Bool = false, names: [String] = []) {
        self.date = date
        self.count = count
        self.full = full
        self.limit = limit
        self.blocked = blocked
        self.names = names
    }
}

public struct RoundDetail: Hashable, Codable, Sendable {
    public var turnLabel: String?
    public var round: Round
    /// Ordered by seniority.
    public var queue: [QueueEntry]
    /// Days with someone off, plus days whose limit differs from the round's default.
    public var calendar: [CalendarDay]
    /// What the signed-in person sees and may do.
    public var viewer: Viewer
    /// Present for managers only.
    public var manager: ManagerPanel?
}

// MARK: - Decided by the backend (backend/src/view.rs); clients only draw these.

/// Status message at the top of a round. `kind` picks the icon, `tone` the colour.
public struct Banner: Hashable, Codable, Sendable {
    /// "up", "pending", "waiting", "returned", "approved", "skipped", "draft" or "closed".
    public var kind: String
    /// "action", "info", "success" or "warning".
    public var tone: String
    public var title: String
    public var body: String?
}

public struct Viewer: Hashable, Codable, Sendable {
    public var showRulesOnEntry: Bool = false
    public var submitLabel: String = "Submit bid"
    public var staffId: Int
    public var isManager: Bool
    public var banner: Banner?
    public var canBid: Bool
    public var allotmentDays: Int
    /// Days to preselect when revising a returned bid.
    public var prefillDates: [DayDate]
    public var approvedDates: [DayDate]
    public var approvedRanges: [String]
    /// Set while your bid awaits approval; it can still be withdrawn.
    public var pendingBidId: Int?
    public var pendingRanges: [String]
    /// True when `canBid` is because you were skipped: the bid is late and won't move the queue.
    public var lateBid: Bool
}

public struct Review: Hashable, Codable, Sendable, Identifiable {
    public var bidId: Int
    public var staffName: String
    public var title: String
    public var dates: [DayDate]
    public var dateRanges: [String]
    public var submittedAt: String?
    /// Sent after the person was skipped; deciding it does not move the queue.
    public var late: Bool

    public var id: Int { bidId }
}

public struct ManagerPanel: Hashable, Codable, Sendable {
    public var heading: String = "Bidding status"
    public var message: String?
    public var canOpen: Bool
    /// The first bid waiting for a decision, if any (same as `reviews.first`).
    public var review: Review?
    /// Every bid waiting for a decision: the on-turn bid first, then late bids.
    public var reviews: [Review]
    /// Set when the person who is up can be skipped.
    public var skipStaffName: String?
}

// MARK: - Request bodies

public struct NewStaff: Codable, Sendable, Hashable {
    public var name: String
    public var email: String
    public var seniorityRank: Int
    public var allotmentDays: Int
    public var role: Role

    public init(name: String, email: String, seniorityRank: Int, allotmentDays: Int, role: Role) {
        self.name = name
        self.email = email
        self.seniorityRank = seniorityRank
        self.allotmentDays = allotmentDays
        self.role = role
    }
}

/// Ask to be added to the list. No sign-in needed; the manager approves it.
public struct NewJoin: Codable, Sendable, Hashable {
    public var name: String
    public var email: String

    public init(name: String, email: String) {
        self.name = name
        self.email = email
    }
}

/// Someone waiting for the manager to approve their request to join.
public struct JoinRequest: Identifiable, Codable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var email: String

    public init(id: Int, name: String, email: String) {
        self.id = id
        self.name = name
        self.email = email
    }
}

/// Changes to a person; omitted fields stay as they are.
public struct StaffUpdate: Codable, Sendable, Hashable {
    public var name: String?
    public var email: String?
    public var seniorityRank: Int?
    public var allotmentDays: Int?
    public var role: Role?

    public init(name: String? = nil, email: String? = nil, seniorityRank: Int? = nil,
                allotmentDays: Int? = nil, role: Role? = nil) {
        self.name = name
        self.email = email
        self.seniorityRank = seniorityRank
        self.allotmentDays = allotmentDays
        self.role = role
    }
}

/// Set (or clear, with nil) the manager's sign-in passcode.
public struct PasscodeUpdate: Codable, Sendable, Hashable {
    public var passcode: String?

    public init(passcode: String?) {
        self.passcode = passcode
    }
}

/// One line in the manager's activity log.
public struct ActivityEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: Int
    /// RFC 3339, UTC.
    public var at: String
    public var actorId: Int?
    public var actorName: String
    /// Stable machine key, e.g. "bid.approved".
    public var action: String
    public var summary: String
    public var roundId: Int?

    public init(id: Int, at: String, actorId: Int?, actorName: String, action: String, summary: String, roundId: Int?) {
        self.id = id
        self.at = at
        self.actorId = actorId
        self.actorName = actorName
        self.action = action
        self.summary = summary
        self.roundId = roundId
    }
}

public struct NewRound: Codable, Sendable, Hashable {
    public var name: String
    public var year: Int
    public var maxOffPerDay: Int
    /// Omitted: the server uses "manager".
    public var approval: Approval?
    public var showNames: Bool?
    /// Omitted (nil): no time limit.
    public var turnHours: Int?
    public var exceptions: [DayLimit]?

    public init(name: String, year: Int, maxOffPerDay: Int, approval: Approval? = nil, showNames: Bool? = nil,
                turnHours: Int? = nil, exceptions: [DayLimit]? = nil) {
        self.name = name
        self.year = year
        self.maxOffPerDay = maxOffPerDay
        self.approval = approval
        self.showNames = showNames
        self.turnHours = turnHours
        self.exceptions = exceptions
    }
}

/// Changes to a draft round (`PUT /api/rounds/{id}`). Nil fields are left out and stay as they are.
/// `turnHours` has three states: nil leaves it alone, `.some(nil)` sends an explicit
/// `null` (turns the limit off), `.some(n)` sets it. `exceptions` replaces the whole list.
public struct RoundUpdate: Encodable, Sendable, Hashable {
    public var name: String?
    public var year: Int?
    public var maxOffPerDay: Int?
    public var approval: Approval?
    public var showNames: Bool?
    public var turnHours: Int??
    public var exceptions: [DayLimit]?

    public init(name: String? = nil, year: Int? = nil, maxOffPerDay: Int? = nil, approval: Approval? = nil,
                showNames: Bool? = nil, turnHours: Int?? = nil, exceptions: [DayLimit]? = nil) {
        self.name = name
        self.year = year
        self.maxOffPerDay = maxOffPerDay
        self.approval = approval
        self.showNames = showNames
        self.turnHours = turnHours
        self.exceptions = exceptions
    }

    // Key names are converted to snake_case by the encoder's key strategy.
    enum CodingKeys: String, CodingKey {
        case name, year, maxOffPerDay, approval, showNames, turnHours, exceptions
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(maxOffPerDay, forKey: .maxOffPerDay)
        try c.encodeIfPresent(approval, forKey: .approval)
        try c.encodeIfPresent(showNames, forKey: .showNames)
        if let turnHours {
            if let hours = turnHours {
                try c.encode(hours, forKey: .turnHours)
            } else {
                try c.encodeNil(forKey: .turnHours)
            }
        }
        try c.encodeIfPresent(exceptions, forKey: .exceptions)
    }
}

public struct BidSubmission: Codable, Sendable, Hashable {
    public var dates: [DayDate]
    public init(dates: [DayDate]) { self.dates = dates }
}

public struct ReturnBid: Codable, Sendable, Hashable {
    public var note: String
    public init(note: String) { self.note = note }
}

/// Error body for any non-2xx response: `{ "error": "message" }`.
public struct APIErrorBody: Codable, Sendable {
    public var error: String
}

// MARK: - Decoding servers from before per-round settings
//
// The new fields are always sent by the current backend, but a server started from an
// older build leaves them out. Decoding falls back to the old behaviour instead of
// failing the whole screen: manager approval, no time limit, no names, no exceptions.

extension Round {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        year = try c.decode(Int.self, forKey: .year)
        status = try c.decode(RoundStatus.self, forKey: .status)
        statusLabel = try c.decode(String.self, forKey: .statusLabel)
        summary = try c.decode(String.self, forKey: .summary)
        maxOffPerDay = try c.decode(Int.self, forKey: .maxOffPerDay)
        currentStaffId = try c.decodeIfPresent(Int.self, forKey: .currentStaffId)
        approval = try c.decodeIfPresent(Approval.self, forKey: .approval) ?? .manager
        showNames = try c.decodeIfPresent(Bool.self, forKey: .showNames) ?? false
        turnHours = try c.decodeIfPresent(Int.self, forKey: .turnHours)
        exceptions = try c.decodeIfPresent([DayLimit].self, forKey: .exceptions) ?? []
        turnDeadlineAt = try c.decodeIfPresent(String.self, forKey: .turnDeadlineAt)
        rules = try c.decodeIfPresent([String].self, forKey: .rules) ?? []
    }
}

extension Bid {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        roundId = try c.decode(Int.self, forKey: .roundId)
        staffId = try c.decode(Int.self, forKey: .staffId)
        dates = try c.decode([DayDate].self, forKey: .dates)
        dateRanges = try c.decode([String].self, forKey: .dateRanges)
        status = try c.decode(BidStatus.self, forKey: .status)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        submittedAt = try c.decodeIfPresent(String.self, forKey: .submittedAt)
        decidedAt = try c.decodeIfPresent(String.self, forKey: .decidedAt)
        late = try c.decodeIfPresent(Bool.self, forKey: .late) ?? false
    }
}

extension CalendarDay {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(DayDate.self, forKey: .date)
        count = try c.decode(Int.self, forKey: .count)
        full = try c.decode(Bool.self, forKey: .full)
        limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? (full ? count : count + 1)
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
        names = try c.decodeIfPresent([String].self, forKey: .names) ?? []
    }
}

extension Viewer {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        staffId = try c.decode(Int.self, forKey: .staffId)
        isManager = try c.decode(Bool.self, forKey: .isManager)
        banner = try c.decodeIfPresent(Banner.self, forKey: .banner)
        showRulesOnEntry = try c.decodeIfPresent(Bool.self, forKey: .showRulesOnEntry) ?? false
        canBid = try c.decode(Bool.self, forKey: .canBid)
        allotmentDays = try c.decode(Int.self, forKey: .allotmentDays)
        prefillDates = try c.decode([DayDate].self, forKey: .prefillDates)
        approvedDates = try c.decode([DayDate].self, forKey: .approvedDates)
        approvedRanges = try c.decode([String].self, forKey: .approvedRanges)
        pendingBidId = try c.decodeIfPresent(Int.self, forKey: .pendingBidId)
        pendingRanges = try c.decode([String].self, forKey: .pendingRanges)
        submitLabel = try c.decodeIfPresent(String.self, forKey: .submitLabel) ?? "Submit bid"
        lateBid = try c.decodeIfPresent(Bool.self, forKey: .lateBid) ?? false
    }
}

extension Review {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bidId = try c.decode(Int.self, forKey: .bidId)
        staffName = try c.decode(String.self, forKey: .staffName)
        title = try c.decode(String.self, forKey: .title)
        dates = try c.decode([DayDate].self, forKey: .dates)
        dateRanges = try c.decode([String].self, forKey: .dateRanges)
        submittedAt = try c.decodeIfPresent(String.self, forKey: .submittedAt)
        late = try c.decodeIfPresent(Bool.self, forKey: .late) ?? false
    }
}

extension ManagerPanel {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        heading = try c.decodeIfPresent(String.self, forKey: .heading) ?? "Bidding status"
        canOpen = try c.decode(Bool.self, forKey: .canOpen)
        review = try c.decodeIfPresent(Review.self, forKey: .review)
        reviews = try c.decodeIfPresent([Review].self, forKey: .reviews) ?? review.map { [$0] } ?? []
        skipStaffName = try c.decodeIfPresent(String.self, forKey: .skipStaffName)
    }
}
