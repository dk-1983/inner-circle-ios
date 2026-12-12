import XCTest
@testable import InnerCircle

final class ServerTests: XCTestCase {
    func testAddress() throws {
        let server = try XCTUnwrap(Server(" IC.4vrs.store:443/ "))
        XCTAssertEqual(server.url.absoluteString, "https://ic.4vrs.store")
        XCTAssertTrue(server.allows(try XCTUnwrap(URL(string: "https://ic.4vrs.store/chat"))))
        for url in ["http://ic.4vrs.store", "https://ic.4vrs.store.example", "https://ic.4vrs.store:444"] {
            XCTAssertFalse(server.allows(try XCTUnwrap(URL(string: url))))
        }
        for value in ["", "http://example.org", "user@example.org", "example.org/path", "example.org#key", "example.org:65536", "example.org?x=1"] {
            XCTAssertNil(Server(value), value)
        }
    }

    func testSignIn() throws {
        let server = try XCTUnwrap(Server("example.org:8443"))
        let request = try server.request(login: "test", password: "example")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://example.org:8443/api/v1/users/sign-in")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://example.org:8443")
        XCTAssertEqual(try JSONDecoder().decode([String:String].self, from: XCTUnwrap(request.httpBody)), ["login":"test", "password":"example"])
    }

    func testSession() throws {
        let token = String(repeating: "a", count: 64)
        func response(_ value: String, _ date: String) throws -> Data {
            try JSONEncoder().encode(["token": value, "expiresAt": date])
        }
        for date in ["2099-01-01T00:00:00Z", "2099-01-01T00:00:00.123456Z", "2099-01-01T09:00:00.123456789+09:00"] {
            XCTAssertEqual(try Server.token(response(token, date)), token)
            XCTAssertThrowsError(try Server.token(response(token + "'", date)))
            XCTAssertThrowsError(try Server.token(response(String(repeating: "z", count: 64), date)))
        }
        XCTAssertThrowsError(try Server.token(response(token, "09:00:00")))
        XCTAssertThrowsError(try Server.token(response(token, "2000-01-01T00:00:00Z")))
    }
}