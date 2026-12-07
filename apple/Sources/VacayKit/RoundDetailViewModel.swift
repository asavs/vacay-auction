import Foundation
import Observation

// The backend decides the wording and what each person may do (`viewer` and `manager` on
// RoundDetail). This model keeps only the in-progress day selection and the network calls.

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
    /// Returned-bid dates we already copied into `selection`, so polling doesn't clobber edits.
    @ObservationIgnored private var prefilled: [DayDate] = []

    public init(roundId: Int, me: Staff, client: APIClient, detail: RoundDetail? = nil) {
        self.roundId = roundId
        self.me = me
        self.client = client
        if let detail { apply(detail) }
    }

    // MARK: Derived state

    public var round: Round? { detail?.round }
    public var queue: [QueueEntry] { detail?.queue ?? [] }
    public var banner: Banner? { detail?.viewer.banner }
    public var manager: ManagerPanel? { detail?.manager }
    public var allotment: Int { detail?.viewer.allotmentDays ?? me.allotmentDays }
    public var isManager: Bool { me.isManager }
    public var canBid: Bool { detail?.viewer.canBid ?? false }

    public var counterText: String { "\(selection.count) of \(allotment) selected" }
    public var canSubmit: Bool { canBid && !selection.isEmpty && selection.count <= allotment && !isWorking }

    public func calendarInfo(for day: DayDate) -> CalendarDay? {
        calendarIndex[day]
    }

    /// `detail.calendar` by date, rebuilt whenever a new detail arrives.
    public private(set) var calendarIndex: [DayDate: CalendarDay] = [:]

    /// Whether any day of the round is blocked (nobody may be off).
    public var hasBlockedDays: Bool { detail?.calendar.contains(where: \.blocked) ?? false }

    public func isSelected(_ day: DayDate) -> Bool { selection.contains(day) }

    /// Whether tapping `day` would do something.
    public func isSelectable(_ day: DayDate) -> Bool {
        guard canBid else { return false }
        if selection.contains(day) { return true } // can always deselect
        if let info = calendarInfo(for: day), info.full || info.blocked { return false }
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

    /// Takes back a bid that is still awaiting approval; the person is up again with their days kept.
    public func withdraw(bidId: Int) async {
        await perform { try await self.client.send(API.withdrawBid(bidId)) }
    }

    public func approve(bidId: Int) async {
        await perform { try await self.client.send(API.approveBid(bidId)) }
    }

    public func returnBid(bidId: Int, note: String) async {
        await perform { try await self.client.send(API.returnBid(bidId, note: note)) }
    }

    /// Saves a draft round's settings, then reloads. Errors are thrown for the sheet to show.
    public func updateSettings(_ update: RoundUpdate) async throws {
        isWorking = true
        defer { isWorking = false }
        _ = try await client.send(API.updateRound(roundId, update))
        apply(try await client.send(API.round(roundId)))
        errorMessage = nil
    }

    public func skipCurrent() async {
        await perform { try await self.client.send(API.skipCurrent(roundId: self.roundId)) }
    }

    public static func index(_ calendar: [CalendarDay]) -> [DayDate: CalendarDay] {
        Dictionary(calendar.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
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
        calendarIndex = RoundDetailViewModel.index(newDetail.calendar)
        if !canBid {
            selection.removeAll()
            prefilled = [] // so a withdrawn bid's days are offered again
        }
        prefillFromReturnedBid()
    }

    /// When a bid comes back returned, start the person from their previous picks.
    private func prefillFromReturnedBid() {
        guard canBid, let dates = detail?.viewer.prefillDates, !dates.isEmpty, dates != prefilled else { return }
        prefilled = dates
        if selection.isEmpty { selection = Set(dates) }
    }
}
