import Foundation

enum AppleRegistrationFailure: String, Error {
    case invalid = "push.apple_invalid"
    case conflict = "push.apple_conflict"
    case unavailable = "push.apple_unavailable"

    static func parse(_ response: HTTPURLResponse) -> Self? {
        if let code = response.value(forHTTPHeaderField: "Inner-Feedback"),
           let known = Self(rawValue: code) { return known }
        switch response.statusCode {
        case 400: return .invalid
        case 409: return .conflict
        case 503: return .unavailable
        default: return nil
        }
    }
}

struct Server: Equatable {
    let url: URL

    init?(_ input: String) {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = address.contains("://") ? address : "https://" + address
        guard !raw.contains("\\"), !raw.contains("%"), !raw.contains(where: { $0.isWhitespace }),
              var c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil,
              c.query == nil, c.fragment == nil, ["", "/"].contains(c.path),
              !raw.trimmingCharacters(in: CharacterSet(charactersIn: "/")).hasSuffix(":"),
              (1...65535).contains(c.port ?? 443) else { return nil }
        c.scheme = "https"
        c.host = host.lowercased()
        if c.port == 443 { c.port = nil }
        c.path = ""
        guard let value = c.url else { return nil }
        url = value
    }

    func allows(_ target: URL) -> Bool {
        target.scheme?.lowercased() == "https" && target.host?.lowercased() == url.host &&
        (target.port ?? 443) == (url.port ?? 443) && target.user == nil && target.password == nil
    }

    func enrollmentCode(_ input: String) throws -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var code = value
        if value.contains("#") {
            let parts = value.components(separatedBy: "#")
            guard parts.count == 2, parts[0].lowercased().hasPrefix("https://"),
                  Server(parts[0]) == self, parts[1].hasPrefix("enroll=") else { throw Feedback.invitation }
            code = String(parts[1].dropFirst("enroll=".count))
        }
        guard Self.validHex(code) else { throw Feedback.invitation }
        return code
    }

    func request(login: String, password: String, remember: Bool = false, invitation: String? = nil, otp: String = "") throws -> URLRequest {
        let path = invitation == nil ? "api/v1/users/sign-in" : "api/v1/users/setup"
        var request = URLRequest(url: url.appending(path: path), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(url.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields: [String: Any] = ["login": login, "password": password]
        if let invitation { fields["code"] = try enrollmentCode(invitation) }
        else {
            if remember { fields["remember"] = true }
            if !otp.isEmpty { fields["otp"] = otp }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return request
    }

    func send(_ request: URLRequest, expected: Int, setup: Bool = false) async throws -> Data {
        let client = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { client.finishTasksAndInvalidate() }
        let (data, response) = try await client.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 && request.url?.path == "/api/v1/push/check" { throw URLError(.resourceUnavailable) }
        if http.statusCode != expected, request.url?.path == "/api/v1/push/apple",
           let failure = AppleRegistrationFailure.parse(http) { throw failure }
        guard http.statusCode == expected else { throw Feedback.failure(http.statusCode, setup: setup, code: request.url?.path == "/api/v1/users/sign-in" ? http.value(forHTTPHeaderField: "Inner-Feedback") : nil) }
        return data
    }

    func setup(login: String, password: String, invitation: String) async throws {
        _ = try await send(request(login: login, password: password, invitation: invitation), expected: 204, setup: true)
    }

    func signIn(login: String, password: String, remember: Bool, otp: String = "") async throws -> Data {
        try await send(request(login: login, password: password, remember: remember, otp: otp), expected: 201)
    }

    func validate(_ token: String) async throws {
        var request = URLRequest(url: url.appending(path: "api/v1/session"), timeoutInterval: 15)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        _ = try await send(request, expected: 200)
    }

    private static func validHex(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func token(_ data: Data) throws -> String {
        struct Reply: Decodable { let token: String; let expiresAt: String }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        if reply.expiresAt.contains(".") { parser.formatOptions.insert(.withFractionalSeconds) }
        guard validHex(reply.token),
              let expiry = parser.date(from: reply.expiresAt), expiry > Date()
        else { throw URLError(.badServerResponse) }
        return reply.token
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
