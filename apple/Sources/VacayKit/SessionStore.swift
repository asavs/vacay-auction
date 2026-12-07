import Foundation
import Observation

/// Who is using the app (prototype auth: a staff id, plus an optional manager
/// passcode) and which server to talk to. Preferences are remembered in
/// UserDefaults; the passcode is kept in the Keychain where possible.
@MainActor
@Observable
public final class SessionStore {
    public static let staffIdKey = "vacay.currentStaffId"
    public static let baseURLKey = "vacay.baseURL"
    public static let passcodeService = "vacay.managerPasscode"
    public static let passcodeAccount = "manager"

    public private(set) var staffList: [Staff] = []
    public private(set) var currentUser: Staff?
    public private(set) var baseURLString: String
    public private(set) var passcode: String?
    public private(set) var isLoading = false
    public var errorMessage: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let urlSession: URLSession

    public init(defaults: UserDefaults = .standard, urlSession: URLSession = .shared) {
        self.defaults = defaults
        self.urlSession = urlSession
        self.baseURLString = defaults.string(forKey: SessionStore.baseURLKey)
            ?? APIClient.defaultBaseURL.absoluteString
        self.passcode = Keychain.string(service: SessionStore.passcodeService,
                                       account: SessionStore.passcodeAccount, fallback: defaults)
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
        APIClient(baseURL: baseURL, staffId: currentUser?.id, passcode: passcode, session: urlSession)
    }

    public func setBaseURL(_ string: String) {
        baseURLString = string
        defaults.set(string, forKey: SessionStore.baseURLKey)
    }

    /// Sign in as `staff`. Throws `APIError.server(401, "manager passcode required")`
    /// when the manager set a passcode and `passcode` was missing or wrong; the
    /// picker then asks for one and calls this again.
    public func signIn(_ staff: Staff, passcode: String? = nil) async throws {
        if let passcode { rememberPasscode(passcode.trimmingCharacters(in: .whitespaces)) }
        let probe = APIClient(baseURL: baseURL, staffId: staff.id, passcode: self.passcode, session: urlSession)
        let me = try await probe.send(API.me())
        currentUser = me
        defaults.set(me.id, forKey: SessionStore.staffIdKey)
        errorMessage = nil
    }

    /// Remember (or clear, with nil or "") the passcode and send it from now on.
    public func rememberPasscode(_ passcode: String?) {
        let value = passcode?.isEmpty == false ? passcode : nil
        self.passcode = value
        Keychain.set(value, service: SessionStore.passcodeService,
                     account: SessionStore.passcodeAccount, fallback: defaults)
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
                if let match = staffList.first(where: { $0.id == id }) {
                    do {
                        try await signIn(match)
                    } catch let error as APIError where error.isPasscodeRequired {
                        // A passcode is needed again: ask on the picker.
                        currentUser = nil
                        defaults.removeObject(forKey: SessionStore.staffIdKey)
                    }
                } else {
                    currentUser = nil
                    defaults.removeObject(forKey: SessionStore.staffIdKey)
                }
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
        rememberPasscode(nil)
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
