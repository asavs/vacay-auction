import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
}

/// A typed description of one API call. Build them with the `API` factory.
public struct Endpoint<Response: Decodable & Sendable>: Sendable {
    public let method: HTTPMethod
    /// Path relative to the base URL, e.g. "/api/rounds/3".
    public let path: String
    public let body: Data?
    /// Whether the `X-Staff-Id` header must be sent.
    public let requiresAuth: Bool

    public init(method: HTTPMethod, path: String, body: Data? = nil, requiresAuth: Bool = true) {
        self.method = method
        self.path = path
        self.body = body
        self.requiresAuth = requiresAuth
    }
}

/// Every endpoint in the contract.
public enum API {
    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        // Encoding plain structs of strings/ints cannot fail.
        return try! encoder.encode(value)
    }

    public static func listStaff() -> Endpoint<[Staff]> {
        Endpoint(method: .get, path: "/api/staff", requiresAuth: false)
    }

    public static func createStaff(_ staff: NewStaff) -> Endpoint<Staff> {
        Endpoint(method: .post, path: "/api/staff", body: encode(staff))
    }

    public static func me() -> Endpoint<Staff> {
        Endpoint(method: .get, path: "/api/me")
    }

    public static func yearHome() -> Endpoint<YearHome> {
        Endpoint(method: .get, path: "/api/years")
    }

    public static func listRounds() -> Endpoint<[Round]> {
        Endpoint(method: .get, path: "/api/rounds")
    }

    public static func createRound(_ round: NewRound) -> Endpoint<Round> {
        Endpoint(method: .post, path: "/api/rounds", body: encode(round))
    }

    /// Changes a draft round's settings. The server answers 409 once the round is open.
    public static func updateRound(_ id: Int, _ update: RoundUpdate) -> Endpoint<Round> {
        Endpoint(method: .put, path: "/api/rounds/\(id)", body: encode(update))
    }

    public static func round(_ id: Int) -> Endpoint<RoundDetail> {
        Endpoint(method: .get, path: "/api/rounds/\(id)")
    }

    public static func markRulesSeen(_ id: Int) -> Endpoint<Bool> {
        Endpoint(method: .put, path: "/api/rounds/\(id)/rules-seen")
    }

    public static func openRound(_ id: Int) -> Endpoint<RoundDetail> {
        Endpoint(method: .post, path: "/api/rounds/\(id)/open")
    }

    public static func submitBid(roundId: Int, dates: [DayDate]) -> Endpoint<Bid> {
        Endpoint(method: .post, path: "/api/rounds/\(roundId)/bids",
                 body: encode(BidSubmission(dates: dates.sorted())))
    }

    public static func approveBid(_ id: Int) -> Endpoint<RoundDetail> {
        Endpoint(method: .post, path: "/api/bids/\(id)/approve")
    }

    public static func withdrawBid(_ id: Int) -> Endpoint<RoundDetail> {
        Endpoint(method: .post, path: "/api/bids/\(id)/withdraw")
    }

    public static func returnBid(_ id: Int, note: String) -> Endpoint<RoundDetail> {
        Endpoint(method: .post, path: "/api/bids/\(id)/return", body: encode(ReturnBid(note: note)))
    }

    public static func skipCurrent(roundId: Int) -> Endpoint<RoundDetail> {
        Endpoint(method: .post, path: "/api/rounds/\(roundId)/skip")
    }
}

public enum APIError: Error, Equatable, LocalizedError, Sendable {
    /// The server answered non-2xx; `message` comes from `{ "error": ... }` when present.
    case server(status: Int, message: String)
    /// Could not reach the server.
    case transport(String)
    /// The response was not the JSON we expected.
    case decoding(String)
    /// An authenticated call was attempted with no staff selected.
    case notSignedIn
    case invalidURL(String)

    public var errorDescription: String? {
        switch self {
        case .server(_, let message): message
        case .transport(let message): "Can't reach the server: \(message)"
        case .decoding(let message): "Unexpected response from server: \(message)"
        case .notSignedIn: "Pick who you are first."
        case .invalidURL(let url): "Invalid server URL: \(url)"
        }
    }
}

/// Thin async/await client over URLSession.
public struct APIClient: Sendable {
    public static let defaultBaseURL = URL(string: "http://localhost:18427")!
    public static let staffIdHeader = "X-Staff-Id"

    public var baseURL: URL
    public var staffId: Int?
    public let session: URLSession

    public init(baseURL: URL = APIClient.defaultBaseURL, staffId: Int? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.staffId = staffId
        self.session = session
    }

    public func withStaffId(_ id: Int?) -> APIClient {
        var copy = self
        copy.staffId = id
        return copy
    }

    /// Builds the URLRequest for an endpoint. Exposed for testing.
    public func makeRequest<R>(_ endpoint: Endpoint<R>) throws -> URLRequest {
        let relative = endpoint.path.hasPrefix("/") ? String(endpoint.path.dropFirst()) : endpoint.path
        let url = baseURL.appending(path: relative)
        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        if let body = endpoint.body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if endpoint.requiresAuth {
            guard let staffId else { throw APIError.notSignedIn }
            request.setValue(String(staffId), forHTTPHeaderField: APIClient.staffIdHeader)
        }
        return request
    }

    public func send<R>(_ endpoint: Endpoint<R>) async throws -> R {
        let request = try makeRequest(endpoint)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport("No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.server(status: http.statusCode, message: APIClient.errorMessage(from: data, status: http.statusCode))
        }
        do {
            return try APIClient.decoder().decode(R.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    static func errorMessage(from data: Data, status: Int) -> String {
        if let body = try? JSONDecoder().decode(APIErrorBody.self, from: data), !body.error.isEmpty {
            return body.error
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let reason = HTTPURLResponse.localizedString(forStatusCode: status)
        return text.isEmpty || text.count > 200 ? "HTTP \(status): \(reason)" : "HTTP \(status): \(text)"
    }
}
