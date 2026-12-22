import XCTest
@testable import InnerCircle

final class RingTests: XCTestCase {
    func testReceiptRequiresEnvelope() throws {
        let chat = UUID().uuidString.lowercased()
        let row = #"[{"chat":"\#(chat)","sequence":"12","envelope":{"ciphertext":"YQ=="}}]"#
        XCTAssertEqual(try Alerts.deliveries(Data(row.utf8)), [chat:["12"]])
        XCTAssertThrowsError(try Alerts.deliveries(Data(row.replacingOccurrences(of:"YQ==",with:"").utf8)))
    }

    func testPreviewOnlyForCurrentBinding() {
        let chat = UUID().uuidString
        let info = ["binding":"current","chat":chat]
        XCTAssertEqual(Alerts.previewChat(info,binding:"current"),chat.lowercased())
        XCTAssertNil(Alerts.previewChat(info,binding:"old"))
        XCTAssertNil(Alerts.previewChat(info,binding:nil))
        XCTAssertNil(Alerts.previewChat(["binding":"current","chat":"invalid"],binding:"current"))
        XCTAssertNil(Alerts.previewChat(["binding":"current","chat":chat,"call":chat],binding:"current"))
    }

    func testIncomingCallBindingAndDeadline() {
        let now = Date()
        let info: [String:Any] = ["binding":"current","chat":UUID().uuidString,"call":UUID().uuidString,"video":true,"expires":Int(now.timeIntervalSince1970)+30]
        XCTAssertTrue(Ring(info,binding:"current",now:now)?.video == true)
        XCTAssertNil(Ring(info,binding:"previous",now:now))
        XCTAssertNil(Ring(info,binding:nil,now:now))
        XCTAssertNil(Ring(info,binding:"current",now:now.addingTimeInterval(-120)))
        var invalid = info
        invalid.removeValue(forKey:"call")
        XCTAssertNil(Ring(invalid,binding:"current",now:now))
        XCTAssertNil(Ring(info,binding:"current",now:now.addingTimeInterval(31)))
    }
}
