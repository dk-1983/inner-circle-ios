import XCTest
@testable import InnerCircle

final class RingTests: XCTestCase {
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
