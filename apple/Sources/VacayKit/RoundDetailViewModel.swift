import Foundation
import Observation

/// What the status banner at the top of a round says to the signed-in person.
public enum StatusBanner: Equatable, Sendable {
    case youreUp
    case waitingOnManager
    case peopleAhead(Int)
    case returned(note: String?)
    case approved
    case skipped
    case notOpenYet
    case closed
    case notInQueue

    public var text: String {
        switch self {
        case .youreUp: "You're up"
        case .waitingOnManager: "Waiting on manager"
        case .peopleAhead(0): "You're next"
        case .peopleAhead(1): "1 person ahead of you"
        case .peopleAhead(let n): "\(n) people ahead of you"
        case .returned(let note):
            if let note, !note.isEmpty { "Returned: \(note)" } else { "Returned by manager" }
        case .approved: "Approved"
        case .skipped: "Skipped. Ask your manager if you still want to bid."
        case .notOpenYet: "This round hasn't opened yet"
        case .closed: "This round is closed"
        case .notInQueue: "You're not in this round's queue"
        }
    }

    public enum Tone: Sendable { case action, info, success, warning }

    public var tone: Tone {
        switch self {
        case .youreUp: .action
        case .approved: .success
        case .returned, .skipped: .warning
        default: .info
        }
    }

    /// Computes the banner for `staffId` in `detail`.
    public static func make(for staffId: Int, in detail: RoundDetail) -> StatusBanner {
        guard let index = detail.queue.firstIndex(where: { $0.staff.id == staffId }) else {
            switch detail.round.status {
            case .draft: return .notOpenYet
            case .closed: return .closed
            case .open: return .notInQueue
            }
        }
        let entry = detail.queue[index]
        switch entry.state {
        case .approved: return .approved
        case .skipped: return .skipped
        default: break
        }
        switch detail.round.status {
        case .draft: return .notOpenYet
        case .closed: return .closed
        case .open: break
        }
        switch entry.state {
        case .current: return .youreUp
        case .pendingApproval: return .waitingOnManager
        case .returned: return .returned(note: entry.bid?.note)
        case .waiting:
            let ahead = detail.queue[..<index].filter { !$0.state.isFinished }.count
            return .peopleAhead(ahead)
        case .approved, .skipped: return .approved // handled above
        }
    }
}

@MainActor
@Observable
public final class RoundDetailViewModel {
    public let roundId: Int
    public let me: Staff

    public private(set) var detail: RoundDetail?
    public private(set) var isLoading = false
    public private(set) var isWorking = false
    public var errorMessage: String?
    /// Days the signed-in person has tapped in the calendar.
    public private(set) var selection: Set<DayDate> = []

    @ObservationIgnored public let client: APIClient
    /// Bid whose (returned) dates we already copied into `selection`, so polling doesn't clobber edits.
    @ObservationIgnored private var prefilledBidId: Int?

    public init(roundId: Int, me: Staff, client: APIClient, detail: RoundDetail? = nil) {
        self.roundId = roundId
        self.me = me
        self.client = client
        self.detail = detail
        if detail != nil { prefillFromReturnedBid() }
    }

    // MARK: Derived state

    public var round: Round? { detail?.round }
    public var queue: [QueueEntry] { detail?.queue ?? [] }
    public var myEntry: QueueEntry? { queue.first { $0.staff.id == me.id } }
    public var banner: StatusBanner? { detail.map { StatusBanner.make(for: me.id, in: $0) } }
    public var allotment: Int { me.allotmentDays }
    public var isManager: Bool { me.isManager }

    /// It's my turn: round open, I'm the current person, and I have no bid awaiting approval.
    public var canBid: Bool {
        guard let round, round.status == .open, round.currentStaffId == me.id else { return false }
        return myEntry?.state == .current || myEntry?.state == .returned
    }

    public var currentEntry: QueueEntry? {
        guard let id = round?.currentStaffId else { return nil }
        return queue.first { $0.staff.id == id }
    }

    /// The bid waiting for the manager, if any.
    public var pendingEntry: QueueEntry? {
        queue.first { $0.state == .pendingApproval && $0.bid != nil }
    }

    public var canOpen: Bool { isManager && round?.status == .draft }
    public var canSkip: Bool { isManager && round?.status == .open && round?.currentStaffId != nil }

    public var counterText: String { "\(selection.count) of \(allotment) days" }
    public var canSubmit: Bool { canBid && !selection.isEmpty && selection.count <= allotment && !isWorking }

    public func calendarInfo(for day: DayDate) -> CalendarDay? {
        calendarIndex[day]
    }

    private var calendarIndex: [DayDate: CalendarDay] {
        Dictionary((detail?.calendar ?? []).map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func isSelected(_ day: DayDate) -> Bool { selection.contains(day) }

    /// Whether tapping `day` would do something.
    public func isSelectable(_ day: DayDate) -> Bool {
        guard canBid else { return false }
        if selection.contains(day) { return true } // can always deselect
        if calendarInfo(for: day)?.full == true { return false }
        return selection.count < allotment
    }

    // MARK: Actions

    public func toggle(_ day: DayDate) {
        if selection.contains(day) {
            selection.remove(day)
        } else if isSelectable(day) {
            selection.insert(day)
        }
    }

    public func clearSelection() { selection.removeAll() }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            apply(try await client.send(API.round(roundId)))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Reloads every `interval` seconds until the calling task is cancelled
    /// (attach with SwiftUI's `.task {}` so it stops when the view disappears).
    public func poll(every interval: Duration = .seconds(10)) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            if Task.isCancelled || isWorking { continue }
            await load()
        }
    }

    public func submit() async {
        guard canSubmit else { return }
        await perform {
            _ = try await self.client.send(API.submitBid(roundId: self.roundId, dates: Array(self.selection)))
            self.selection.removeAll()
            return try await self.client.send(API.round(self.roundId))
        }
    }

    public func openRound() async {
        await perform { try await self.client.send(API.openRound(self.roundId)) }
    }

    public func approve(_ bid: Bid) async {
        await perform { try await self.client.send(API.approveBid(bid.id)) }
    }

    public func returnBid(_ bid: Bid, note: String) async {
        await perform { try await self.client.send(API.returnBid(bid.id, note: note)) }
    }

    public func skipCurrent() async {
        await perform { try await self.client.send(API.skipCurrent(roundId: self.roundId)) }
    }

    // MARK: Private

    private func perform(_ work: @MainActor () async throws -> RoundDetail) async {
        isWorking = true
        defer { isWorking = false }
        do {
            apply(try await work())
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func apply(_ newDetail: RoundDetail) {
        detail = newDetail
        if !canBid { selection.removeAll() }
        prefillFromReturnedBid()
    }

    /// When a bid comes back returned, start the person from their previous picks.
    private func prefillFromReturnedBid() {
        guard canBid, let entry = myEntry, entry.state == .returned,
              let bid = entry.bid, bid.id != prefilledBidId else { return }
        prefilledBidId = bid.id
        if selection.isEmpty {
            selection = Set(bid.dates.prefix(allotment))
        }
    }
}
