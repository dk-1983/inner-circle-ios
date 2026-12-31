import XCTest
@testable import InnerCircle

final class ServerTests: XCTestCase {
    func testContactURL() {
        let path = "innercircle://chat.example:8443/contact/anna"
        XCTAssertTrue(ContactLinks.valid(path))
        for bad in [path + "?contact=bob", path + "#key=x", path + "/extra", "innercircle://user@chat.example/contact/anna"] {
            XCTAssertFalse(ContactLinks.valid(bad))
        }
    }
    func testAppleFeedbackAndLegacyStatus() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/api/v1/push/apple"))
        for (status,code) in [(400,"push.apple_invalid"),(409,"push.apple_conflict"),(503,"push.apple_unavailable")] {
            for headers in [[:], ["Inner-Feedback":code]] {
                let response = try XCTUnwrap(HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:headers))
                XCTAssertEqual(AppleRegistrationFailure.parse(response)?.rawValue,code)
            }
        }
    }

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

    func testSecondStep() throws {
        let server = try XCTUnwrap(Server("example.org"))
        let request = try server.request(login: "test", password: "example", otp: "012345")
        let fields = try JSONDecoder().decode([String:String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(fields["otp"], "012345")
        XCTAssertEqual(Feedback.failure(403, setup: false, code: "auth.otp_required"), .otpRequired)
        XCTAssertEqual(Feedback.failure(403, setup: false, code: "auth.otp_invalid"), .otpInvalid)
        XCTAssertEqual(Feedback.failure(403, setup: false), .invalidServer)
    }

    func testSignIn() throws {
        let server = try XCTUnwrap(Server("example.org:8443"))
        let request = try server.request(login: "test", password: "example")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://example.org:8443/api/v1/users/sign-in")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://example.org:8443")
        XCTAssertEqual(try JSONDecoder().decode([String:String].self, from: XCTUnwrap(request.httpBody)), ["login":"test", "password":"example"])
    }

    func testInvitationAndRememberedLogin() throws {
        let server = try XCTUnwrap(Server("example.org"))
        let code = String(repeating: "a", count: 64)
        for value in [code, "https://example.org:443/#enroll=" + code] {
            let setup = try server.request(login: "user", password: "example password", invitation: value)
            XCTAssertEqual(setup.url?.path, "/api/v1/users/setup")
            let fields = try JSONDecoder().decode([String:String].self, from: XCTUnwrap(setup.httpBody))
            XCTAssertEqual(fields["code"], code)
            XCTAssertNil(fields["remember"])
        }
        for host in ["http://example.org", "https://example.org:444", "https://other.example"] {
            XCTAssertThrowsError(try server.enrollmentCode(host + "/#enroll=" + code))
        }
        let login = try server.request(login: "user", password: "example", remember: true)
        let fields = try JSONSerialization.jsonObject(with: XCTUnwrap(login.httpBody)) as? [String:Any]
        XCTAssertEqual(fields?["remember"] as? Bool, true)
        XCTAssertNil(fields?["code"])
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
