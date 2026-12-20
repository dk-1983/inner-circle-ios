import XCTest
@testable import InnerCircle

final class ShareTests: XCTestCase {
    func testBoundariesAndNames() {
        func item(_ name: String,_ value: String) -> ShareDraft {
            ShareDraft(id:UUID(),name:name,type:"text/plain",text:true,data:Data(value.utf8),created:Date())
        }
        XCTAssertNoThrow(try item("text","Привет").validate())
        XCTAssertThrowsError(try item("text","  ").validate())
        XCTAssertThrowsError(try item("../text","hi").validate())
        XCTAssertThrowsError(try item("text",String(repeating:"A",count:4001)).validate())
    }
}
