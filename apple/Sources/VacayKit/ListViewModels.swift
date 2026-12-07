import Foundation
import Observation

@MainActor
@Observable
public final class RoundsViewModel {
    public private(set) var rounds: [Round] = []
    public private(set) var isLoading = false
    public var errorMessage: String?

    @ObservationIgnored public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            rounds = try await client.send(API.listRounds())
                .sorted { ($0.year, $0.id) > ($1.year, $1.id) }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Creates a draft round and reloads the list. Errors are thrown for the sheet to show.
    @discardableResult
    public func create(_ newRound: NewRound) async throws -> Round {
        let round = try await client.send(API.createRound(newRound))
        await load()
        return round
    }
}

/// The fields of the new-round / edit-settings sheet. Local form state only.
public struct RoundSettingsForm: Hashable, Sendable {
    public var name: String
    public var year: Int
    public var maxOffPerDay: Int
    public var approval: Approval
    public var limitTurns: Bool
    /// Kept while the limit is off so turning it back on restores the last value.
    public var turnHours: Int
    public var showNames: Bool
    public var exceptions: [DayLimit]

    public static let defaultTurnHours = 48

    /// Defaults for a new round.
    public init(year: Int) {
        name = ""
        self.year = year
        maxOffPerDay = 2
        approval = .manager
        limitTurns = true
        turnHours = Self.defaultTurnHours
        showNames = false
        exceptions = []
    }

    /// Prefilled from an existing round.
    public init(round: Round) {
        name = round.name
        year = round.year
        maxOffPerDay = round.maxOffPerDay
        approval = round.approval
        limitTurns = round.turnHours != nil
        turnHours = round.turnHours ?? Self.defaultTurnHours
        showNames = round.showNames
        exceptions = round.exceptions
    }

    /// The name to send: the typed one, or "<year> vacation bid" when left blank.
    public var resolvedName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "\(year) vacation bid" : trimmed
    }

    public var newRound: NewRound {
        NewRound(name: resolvedName, year: year, maxOffPerDay: maxOffPerDay, approval: approval,
                 showNames: showNames, turnHours: limitTurns ? turnHours : nil, exceptions: exceptions)
    }

    /// Every field, with an explicit null for `turn_hours` when the limit is off.
    public var update: RoundUpdate {
        RoundUpdate(name: resolvedName, year: year, maxOffPerDay: maxOffPerDay, approval: approval,
                    showNames: showNames, turnHours: .some(limitTurns ? turnHours : nil), exceptions: exceptions)
    }

    /// Adds a range and keeps the list in date order.
    public mutating func addException(_ limit: DayLimit) {
        exceptions.append(limit)
        exceptions.sort { $0.startDate < $1.startDate }
    }
}

@MainActor
@Observable
public final class StaffAdminViewModel {
    public private(set) var staff: [Staff] = []
    public private(set) var joinRequests: [JoinRequest] = []
    public private(set) var isLoading = false
    public var errorMessage: String?

    @ObservationIgnored public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// Suggested seniority rank for a new hire: one after the most junior person.
    public var nextSeniorityRank: Int { (staff.map(\.seniorityRank).max() ?? 0) + 1 }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            staff = try await client.send(API.listStaff()).sorted { $0.seniorityRank < $1.seniorityRank }
            joinRequests = try await client.send(API.listJoinRequests())
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func add(_ newStaff: NewStaff) async -> Staff? {
        do {
            let created = try await client.send(API.createStaff(newStaff))
            await load()
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Approve a join request. Returns the new person, or nil with `errorMessage` set.
    @discardableResult
    public func approve(_ request: JoinRequest) async -> Staff? {
        do {
            let staff = try await client.send(API.approveJoin(request.id))
            await load()
            return staff
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func reject(_ request: JoinRequest) async {
        do {
            _ = try await client.send(API.rejectJoin(request.id))
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Changes a person's details. Errors are thrown for the sheet to show.
    @discardableResult
    public func update(_ id: Int, _ update: StaffUpdate) async throws -> Staff {
        let staff = try await client.send(API.updateStaff(id, update))
        await load()
        return staff
    }

    /// Removes a person. The server refuses while they have bids or the current turn.
    public func remove(_ id: Int) async throws {
        _ = try await client.send(API.deleteStaff(id))
        await load()
    }
}
