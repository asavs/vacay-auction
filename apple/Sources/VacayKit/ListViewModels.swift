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

    /// Returns the created round, or nil (with `errorMessage` set) on failure.
    @discardableResult
    public func create(_ newRound: NewRound) async -> Round? {
        do {
            let round = try await client.send(API.createRound(newRound))
            await load()
            return round
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

@MainActor
@Observable
public final class StaffAdminViewModel {
    public private(set) var staff: [Staff] = []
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
}
