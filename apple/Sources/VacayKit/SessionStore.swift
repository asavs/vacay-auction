import Foundation
import Observation

/// Who is using the app (prototype auth: just a staff id) and which server to talk to.
/// Both are remembered in UserDefaults.
@MainActor
@Observable
public final class SessionStore {
    public static let staffIdKey = "vacay.currentStaffId"
    public static let baseURLKey = "vacay.baseURL"

    public private(set) var staffList: [Staff] = []
    public private(set) var currentUser: Staff?
    public private(set) var baseURLString: String
    public private(set) var isLoading = false
    public var errorMessage: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let urlSession: URLSession

    public init(defaults: UserDefaults = .standard, urlSession: URLSession = .shared) {
        self.defaults = defaults
        self.urlSession = urlSession
        self.baseURLString = defaults.string(forKey: SessionStore.baseURLKey)
            ?? APIClient.defaultBaseURL.absoluteString
    }

    /// The staff id remembered from a previous launch, if any.
    public var rememberedStaffId: Int? {
        defaults.object(forKey: SessionStore.staffIdKey) as? Int
    }

    public var baseURL: URL {
        URL(string: baseURLString.trimmingCharacters(in: .whitespaces)) ?? APIClient.defaultBaseURL
    }

    /// A client authenticated as the current user (or unauthenticated if none).
    public var client: APIClient {
        APIClient(baseURL: baseURL, staffId: currentUser?.id, session: urlSession)
    }

    public func setBaseURL(_ string: String) {
        baseURLString = string
        defaults.set(string, forKey: SessionStore.baseURLKey)
    }

    /// Loads GET /api/staff for the picker, and restores the remembered user if present.
    public func loadStaff() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await APIClient(baseURL: baseURL, session: urlSession).send(API.listStaff())
            staffList = list.sorted { $0.seniorityRank < $1.seniorityRank }
            errorMessage = nil
            if let id = currentUser?.id ?? rememberedStaffId {
                currentUser = staffList.first { $0.id == id }
                if currentUser == nil { defaults.removeObject(forKey: SessionStore.staffIdKey) }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func select(_ staff: Staff) {
        currentUser = staff
        defaults.set(staff.id, forKey: SessionStore.staffIdKey)
    }

    public func switchUser() {
        currentUser = nil
        defaults.removeObject(forKey: SessionStore.staffIdKey)
    }

    /// Refreshes the current user's record via GET /api/me (e.g. allotment changed).
    public func refreshMe() async {
        guard currentUser != nil else { return }
        do {
            currentUser = try await client.send(API.me())
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
