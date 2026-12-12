import Foundation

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

    func request(login: String, password: String) throws -> URLRequest {
        var request = URLRequest(url: url.appending(path: "api/v1/users/sign-in"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(url.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["login": login, "password": password])
        return request
    }

    func signIn(login: String, password: String) async throws -> String {
        let client = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { client.finishTasksAndInvalidate() }
        let (data, response) = try await client.data(for: request(login: login, password: password))
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if [401, 403].contains(http.statusCode) { throw URLError(.userAuthenticationRequired) }
        guard http.statusCode == 201 else { throw URLError(.badServerResponse) }
        return try Self.token(data)
    }

    static func token(_ data: Data) throws -> String {
        struct Reply: Decodable { let token: String; let expiresAt: String }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        if reply.expiresAt.contains(".") { parser.formatOptions.insert(.withFractionalSeconds) }
        guard reply.token.utf8.count == 64,
              reply.token.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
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