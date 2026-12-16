import CryptoKit
import DeviceCheck
import WebKit

final class MobileProof: NSObject, WKScriptMessageHandlerWithReply {
    let server: Server
    init(server: Server) { self.server = server }

    static func digest(_ origin: String, _ challenge: String) -> Data? {
        guard origin.hasPrefix("https://"), Data(base64Encoded: challenge)?.count == 32 else { return nil }
        return Data(SHA256.hash(data: Data("Inner Circle mobile v1\n\(origin)\n\(challenge)".utf8)))
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let frame = message.frameInfo
        let origin = server.url.absoluteString
        let service = DCAppAttestService.shared
        guard service.isSupported, frame.isMainFrame,
              frame.securityOrigin.protocol == "https",
              frame.securityOrigin.host.lowercased() == server.url.host,
              (frame.securityOrigin.port == 0 ? 443 : frame.securityOrigin.port) == (server.url.port ?? 443),
              let data = message.body as? [String:String], let value = data["challenge"],
              let hash = Self.digest(origin, value) else { replyHandler(nil, "unavailable"); return }
        Task { @MainActor in
            do {
                var proof = ["platform":"ios"]
                let id: String
                if let saved = data["keyId"], Data(base64Encoded: saved)?.count == 32 {
                    id = saved
                } else {
                    id = try await service.generateKey()
                    let attestation = try await service.attestKey(id, clientDataHash: hash)
                    proof["attestation"] = attestation.base64EncodedString()
                }
                let assertion = try await service.generateAssertion(id, clientDataHash: hash)
                proof["keyId"] = id
                proof["assertion"] = assertion.base64EncodedString()
                replyHandler(proof, nil)
            } catch { replyHandler(nil, "unavailable") }
        }
    }
}
