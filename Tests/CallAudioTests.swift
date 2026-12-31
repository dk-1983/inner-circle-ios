import AVFoundation
import XCTest
@testable import InnerCircle

final class CallAudioTests: XCTestCase {
    func testCaptureAndRepeatedRoutesLeaveSessionAlone() {
        for route in ["start", "status", "stop"] {
            XCTAssertFalse(CallPort.needsSessionChange(route, current: nil))
        }
        XCTAssertFalse(CallPort.needsSessionChange("speaker", current: .builtInSpeaker))
        XCTAssertFalse(CallPort.needsSessionChange("phone", current: .builtInReceiver))
        XCTAssertFalse(CallPort.needsSessionChange("bluetooth", current: .bluetoothHFP))
        XCTAssertTrue(CallPort.needsSessionChange("phone", current: .builtInSpeaker))
        XCTAssertTrue(CallPort.needsSessionChange("speaker", current: .builtInReceiver))
        XCTAssertTrue(CallPort.needsSessionChange("system", current: .bluetoothHFP))
    }

    func testOutputLabels() {
        XCTAssertEqual(CallPort.name(.builtInReceiver), "phone")
        XCTAssertEqual(CallPort.name(.builtInSpeaker), "speaker")
        XCTAssertEqual(CallPort.name(.bluetoothHFP), "bluetooth")
        XCTAssertEqual(CallPort.name(.headphones), "system")
        XCTAssertEqual(CallPort.name(nil), "system")
    }
}
