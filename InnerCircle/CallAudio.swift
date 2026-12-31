import AVFoundation
import UIKit

enum CallPort {
    // WebKit already owns capture by the time the bridge receives start.
    static func needsSessionChange(_ route: String, current: AVAudioSession.Port?) -> Bool {
        switch route {
        case "speaker", "phone", "bluetooth": return name(current) != route
        case "system": return true
        default: return false
        }
    }

    static func name(_ port: AVAudioSession.Port?) -> String {
        switch port {
        case .builtInReceiver: return "phone"
        case .builtInSpeaker: return "speaker"
        case .bluetoothHFP, .bluetoothLE, .bluetoothA2DP: return "bluetooth"
        default: return "system"
        }
    }
}

@MainActor
final class CallAudio {
    private let session = AVAudioSession.sharedInstance()
    private var call: UUID?
    private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var changed = false

    func stop() {
        guard call != nil else { return }
        call = nil
        if changed {
            try? session.overrideOutputAudioPort(.none)
            try? session.setPreferredInput(nil)
        }
        changed = false
        if let previous {
            try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            self.previous = nil
        }
    }

    func handle(_ id: UUID, _ route: String, callKit: Bool) throws -> [String:Any] {
        if route == "stop" {
            if call == id { stop() }
            return [:]
        }
        if route == "start", call == nil { call = id }
        guard call == id else { throw Failure.unavailable }
        let inputs = session.availableInputs ?? []
        let bluetooth = inputs.first { $0.portType == .bluetoothHFP }
        let builtin = inputs.first { $0.portType == .builtInMic }
        var available = ["system","speaker"]
        if UIDevice.current.userInterfaceIdiom == .phone && builtin != nil { available.append("phone") }
        if bluetooth != nil { available.append("bluetooth") }
        if route != "status" && route != "start" && !available.contains(route) {
            throw Failure.unavailable
        }
        if CallPort.needsSessionChange(route, current: session.currentRoute.outputs.first?.portType) {
            // CallKit prepares its own session before answering. For WebKit only
            // configure a fallback if a manual route needs playAndRecord.
            if !callKit && session.category != .playAndRecord {
                let prior = (session.category, session.mode, session.categoryOptions)
                try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
                if previous == nil { previous = prior }
            }
            changed = true
            if route != "speaker" { try session.overrideOutputAudioPort(.none) }
            switch route {
            case "bluetooth": try session.setPreferredInput(bluetooth)
            case "phone": try session.setPreferredInput(builtin)
            case "speaker": try session.overrideOutputAudioPort(.speaker)
            default: try session.setPreferredInput(nil)
            }
        }
        return ["current": CallPort.name(session.currentRoute.outputs.first?.portType), "available": available]
    }

    private enum Failure: Error { case unavailable }
}
