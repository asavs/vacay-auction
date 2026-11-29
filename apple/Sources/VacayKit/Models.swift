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

    public init(id: Int, name: String, year: Int, status: RoundStatus, statusLabel: String = "", summary: String = "",
                maxOffPerDay: Int, currentStaffId: Int?) {
        self.statusLabel = statusLabel
        self.summary = summary
        self.id = id
        self.name = name
        self.year = year
        self.status = status
        self.maxOffPerDay = maxOffPerDay
        self.currentStaffId = currentStaffId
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

public struct CalendarDay: Hashable, Codable, Sendable {
    public var date: DayDate
    public var count: Int
    public var full: Bool
}

public struct RoundDetail: Hashable, Codable, Sendable {
    public var round: Round
    /// Ordered by seniority.
    public var queue: [QueueEntry]
    /// Only dates with count > 0.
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
}

public struct Review: Hashable, Codable, Sendable, Identifiable {
    public var bidId: Int
    public var staffName: String
    public var title: String
    public var dates: [DayDate]
    public var dateRanges: [String]
    public var submittedAt: String?

    public var id: Int { bidId }
}

public struct ManagerPanel: Hashable, Codable, Sendable {
    public var message: String?
    public var canOpen: Bool
    /// The bid waiting for a decision, if any.
    public var review: Review?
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

public struct NewRound: Codable, Sendable, Hashable {
    public var name: String
    public var year: Int
    public var maxOffPerDay: Int

    public init(name: String, year: Int, maxOffPerDay: Int) {
        self.name = name
        self.year = year
        self.maxOffPerDay = maxOffPerDay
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
