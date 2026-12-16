import XCTest
@testable import InnerCircle

final class MobileProofTests: XCTestCase {
    func testDomainBinding() {
        let challenge = Data(repeating: 1, count: 32).base64EncodedString()
        XCTAssertNotNil(MobileProof.digest("https://inner.example", challenge))
        XCTAssertNil(MobileProof.digest("http://inner.example", challenge))
        XCTAssertNil(MobileProof.digest("https://inner.example", "short"))
        XCTAssertNotEqual(MobileProof.digest("https://inner.example", challenge),
                          MobileProof.digest("https://other.example", challenge))
    }
}
