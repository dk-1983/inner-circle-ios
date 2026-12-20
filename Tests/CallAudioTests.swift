import AVFoundation
import XCTest
@testable import InnerCircle

final class CallAudioTests: XCTestCase {
    func testOutputLabels() {
        XCTAssertEqual(CallPort.name(.builtInReceiver), "phone")
        XCTAssertEqual(CallPort.name(.builtInSpeaker), "speaker")
        XCTAssertEqual(CallPort.name(.bluetoothHFP), "bluetooth")
        XCTAssertEqual(CallPort.name(.headphones), "system")
        XCTAssertEqual(CallPort.name(nil), "system")
    }
}
