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
    public var maxOffPerDay: Int
    public var currentStaffId: Int?

    public init(id: Int, name: String, year: Int, status: RoundStatus, maxOffPerDay: Int, currentStaffId: Int?) {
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
    public var dates: [DayDate]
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

    public var label: String {
        switch self {
        case .waiting: "Waiting"
        case .current: "Up now"
        case .pendingApproval: "Pending approval"
        case .returned: "Returned"
        case .approved: "Approved"
        case .skipped: "Skipped"
        }
    }

    /// True once this person no longer holds up the queue.
    public var isFinished: Bool { self == .approved || self == .skipped }
}

public struct QueueEntry: Hashable, Codable, Sendable, Identifiable {
    public var staff: Staff
    public var state: QueueState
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
