import WebKit
import PushKit
import UserNotifications
import AVFoundation
import CallKit

final class AlertDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Alerts.shared.start()
        return true
    }
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable:Any],
                     fetchCompletionHandler completion: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            completion(await Alerts.shared.receiveInbox(userInfo))
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Alerts.shared.update(token, voip: false)
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Alerts.shared.unavailable = true
    }
}

struct Ring {
    let id: UUID
    let chat: String
    let video: Bool
    let expires: Date

    init?(_ data: [AnyHashable:Any], binding: String?, now: Date = Date()) {
        guard let binding, data["binding"] as? String == binding,
              let name = data["call"] as? String, let id = UUID(uuidString: name),
              let chat = data["chat"] as? String, UUID(uuidString: chat) != nil,
              let video = data["video"] as? Bool, let seconds = data["expires"] as? Int else { return nil }
        expires = Date(timeIntervalSince1970: Double(seconds))
        guard expires > now, expires.timeIntervalSince(now) <= 90 else { return nil }
        self.id = id
        self.chat = chat
        self.video = video
    }
}

@MainActor
final class Alerts: NSObject, WKScriptMessageHandlerWithReply, PKPushRegistryDelegate, CXProviderDelegate, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    private let defaults = UserDefaults.standard
    private let registry = PKPushRegistry(queue: .main)
    private let provider: CXProvider = {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.includesCallsInRecents = false
        config.supportedHandleTypes = [.generic]
        return CXProvider(configuration: config)
    }()
    private let audio = CallAudio()
    func closeAudio(_ view: WKWebView) {
        if web === view { audio.stop() }
    }
    private var connection: Connection?
    private weak var web: WKWebView?
    private var account: String?
    private var alert: String?
    private var voip: String?
    private var pending: [AnyHashable:Any]?
    private var ring: Ring?
    private var answered = false
    private var grantUntil = Date.distantPast

    // A user answering in CallKit cannot interact with a second WebKit prompt.
    func takeMicrophoneGrant(_ view: WKWebView, _ type: WKMediaCaptureType) -> Bool {
        guard view === web, matches, answered, ring != nil, type == .microphone,
              grantUntil > Date(), AVAudioApplication.shared.recordPermission == .granted else { return false }
        grantUntil = .distantPast
        return true
    }
    private var busy = false
    var unavailable = false
    private var binding: String? { defaults.string(forKey: "apple.binding") }
    private var matches: Bool {
        guard let connection, let account else { return false }
        return defaults.string(forKey: "apple.origin") == connection.server.url.absoluteString &&
            defaults.string(forKey: "apple.account") == account && binding != nil
    }

    func start() {
        provider.setDelegate(self, queue: .main)
        UNUserNotificationCenter.current().delegate = self
        registry.delegate = self
        if binding != nil { register() }
    }

    private func register() {
        unavailable = false
        registry.desiredPushTypes = [.voIP]
        UIApplication.shared.registerForRemoteNotifications()
    }

    func open(_ current: Connection, _ view: WKWebView) {
        audio.stop()
        connection = current
        web = view
        account = nil
    }

    func disconnect() {
        audio.stop()
        if let current = connection, matches {
            Task { _ = try? await self.submit(current, nil) }
        }
        clear()
        connection = nil
        web = nil
        account = nil
    }

    private func clear() {
        if let id = ring?.id { end(id, .remoteEnded) }
        pending = nil
        for key in ["apple.binding","apple.origin","apple.account"] { defaults.removeObject(forKey: key) }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        registry.desiredPushTypes = []
        UIApplication.shared.unregisterForRemoteNotifications()
        alert = nil
        voip = nil
    }

    func update(_ data: Data, voip isCall: Bool) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        if isCall { voip = hex } else { alert = hex }
        if !busy, matches, let current = connection, alert != nil, voip != nil {
            Task { _ = await self.configure(current, "refresh") }
        }
    }

    private func submit(_ current: Connection, _ body: [String:String]?) async throws -> String? {
        guard let token = current.token else { throw Feedback.expired }
        let server = current.server
        var req = URLRequest(url: server.url.appending(path: body == nil ? "api/v1/push/subscription" : "api/v1/push/apple"), timeoutInterval: 12)
        req.httpMethod = body == nil ? "DELETE" : "PUT"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(server.url.absoluteString, forHTTPHeaderField: "Origin")
        if let body {
            req.httpBody = try JSONEncoder().encode(body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data = try await server.send(req, expected: body == nil ? 204 : 200)
        if body == nil { return nil }
        let result = try JSONDecoder().decode([String:String].self, from: data)
        guard let id = result["binding"], UUID(uuidString: id) != nil else { throw Feedback.unavailable }
        return id
    }

    private func configure(_ current: Connection, _ action: String) async -> String {
        guard let account, !busy else { return "pushFailed" }
        busy = true
        defer { busy = false }
        do {
            if action == "disable" {
                _ = try await submit(current, nil)
                if current.id == connection?.id { clear() }
                return "pushOff"
            }
            guard let token = current.token, SessionStore.load(current.server) == token else { return "pushAppleRemember" }
            let center = UNUserNotificationCenter.current()
            if action == "enable" {
                guard try await center.requestAuthorization(options: [.alert,.sound]) else { return "pushApplePermission" }
                _ = await AVAudioApplication.requestRecordPermission()
            }
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized else { return "pushApplePermission" }
            if action != "refresh" { register() }
            for _ in 0..<100 {
                if unavailable || (alert != nil && voip != nil) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard let alert, let voip, !unavailable, current.id == connection?.id, account == self.account else { return "pushAppleSetup" }
            #if DEBUG
            let env = "sandbox"
            #else
            let env = "production"
            #endif
            guard let id = try await submit(current, ["environment":env,"alert":alert,"voip":voip]) else { return "pushFailed" }
            guard current.id == connection?.id, account == self.account else {
                _ = try? await submit(current, nil)
                return "pushFailed"
            }
            defaults.set(current.server.url.absoluteString, forKey: "apple.origin")
            defaults.set(account, forKey: "apple.account")
            defaults.set(id, forKey: "apple.binding")
            return AVAudioApplication.shared.recordPermission == .granted ? "pushOn" : "pushAppleNoMic"
        } catch let failure as AppleRegistrationFailure { return failure.rawValue }
        catch Feedback.unavailable { return "pushAppleSetup" }
        catch { return "pushFailed" }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let current = connection, let web, message.webView === web, message.frameInfo.isMainFrame,
              let url = message.frameInfo.request.url, current.server.allows(url),
              let body = message.body as? [String:String], let action = body["action"] else { replyHandler(nil,"unavailable"); return }
        if action == "audioRoute" {
            guard let route = body["route"], let id = UUID(uuidString: body["call"] ?? ""),
                  route == "stop" || web.microphoneCaptureState != .none else {
                replyHandler(nil,"unavailable")
                return
            }
            do { replyHandler(try audio.handle(id, route, callKit: ring?.id == id), nil) }
            catch { replyHandler(nil,"unavailable") }
            return
        }
        if action == "ended" {
            if let id = ring?.id, id.uuidString.lowercased() == body["call"] { end(id,.remoteEnded) }
            replyHandler(true,nil)
            return
        }
        guard let user = body["account"], UUID(uuidString: user) != nil else { replyHandler(nil,"unavailable"); return }
        if action == "attach" {
            account = user
            guard matches else {
                if binding != nil { clear() }
                replyHandler("pushOff",nil)
                return
            }
            route()
        }
        guard account == user else { replyHandler(nil,"unavailable"); return }
        if action == "logout" {
            SessionStore.clear(current.server)
            disconnect()
            replyHandler("pushOff",nil)
            return
        }
        guard ["attach","enable","disable"].contains(action) else { replyHandler(nil,"unavailable"); return }
        let typed = body["feedback"] == "1"
        Task {
            let result = await configure(current,action)
            replyHandler(!typed && result.hasPrefix("push.apple_") ? "pushAppleSetup" : result,nil)
        }
    }

    func insert(_ draft: ShareDraft, progress: (Int) -> Void) async throws {
        guard let web, let current = connection, let account else { throw ShareStatus.selectChat }
        let transfer = draft.id.uuidString
        func send(_ args: [String:Any]) async throws {
            guard connection?.id == current.id, let url = web.url, current.server.allows(url) else { throw ShareStatus.failed }
            let result = try await web.callAsyncJavaScript("return window.innerIOSDraft?.(account, transfer, part)",
                arguments:["account":account,"transfer":transfer,"part":args],in:nil,in:.page)
            guard result as? Bool == true else { throw ShareStatus.selectChat }
        }
        try await send(["name":draft.name,"type":draft.type,"size":draft.data.count,"text":draft.text])
        do {
            let size = draft.data.count
            for offset in stride(from:0,to:size,by:262144) {
                try Task.checkCancellation()
                let end = min(offset+262144,size)
                try await send(["bytes":draft.data[offset..<end].base64EncodedString()])
                progress(end*100/size)
            }
            try Task.checkCancellation()
            try await send(["finish":true])
        } catch {
            try? await send(["cancel":true])
            throw error
        }
    }

    private func route() {
        guard matches, let binding, let account, let pending, pending["binding"] as? String == binding,
              let chat = pending["chat"] as? String, UUID(uuidString: chat) != nil,
              let web, let url = web.url, connection?.server.allows(url) == true else { return }
        self.pending = nil
        web.callAsyncJavaScript("window.innerOpenChat(account, chat)", arguments: ["account":account,"chat":chat], in: nil, in: .page, completionHandler: nil)
    }

    nonisolated static func previewChat(_ info: [AnyHashable:Any], binding: String?) -> String? {
        guard let binding, info["binding"] as? String == binding, info["call"] == nil,
              let chat = info["chat"] as? String, UUID(uuidString:chat) != nil else { return nil }
        return chat.lowercased()
    }

    nonisolated static func deliveries(_ data: Data) throws -> [String:[String]] {
        struct Item: Decodable {
            struct Envelope: Decodable { let ciphertext: Data }
            let chat: UUID
            let sequence: String
            let envelope: Envelope
        }
        let items = try JSONDecoder().decode([Item].self, from: data)
        guard items.count <= 16 else { throw URLError(.badServerResponse) }
        var groups = [String:[String]]()
        for item in items {
            guard let seq = Int64(item.sequence), seq > 0, String(seq) == item.sequence,
                  !item.envelope.ciphertext.isEmpty else { throw URLError(.badServerResponse) }
            groups[item.chat.uuidString.lowercased(), default: []].append(item.sequence)
        }
        return groups
    }

    // A full batch can hide older envelopes. Each confirmed batch advances the inbox.
    static func drainInbox(fetch: () async throws -> Data,
                           confirm: (String, [String]) async throws -> Void) async throws -> Bool {
        var received = false
        var previous = [String:[String]]()
        while !Task.isCancelled {
            let groups = try deliveries(try await fetch())
            guard !groups.isEmpty, groups != previous else { break }
            for (chat, sequences) in groups {
                try await confirm(chat, sequences)
                received = true
            }
            if groups.values.reduce(0, { $0 + $1.count }) < 16 { break }
            previous = groups
        }
        return received
    }

    func receiveInbox(_ info: [AnyHashable:Any]) async -> UIBackgroundFetchResult {
        guard let id = binding, Self.previewChat(info, binding: id) != nil,
              let origin = defaults.string(forKey:"apple.origin"), let server = Server(origin),
              let token = SessionStore.load(server) else { return .noData }
        let until = Date().addingTimeInterval(18)
        func request(_ path: String) throws -> URLRequest {
            guard binding == id, SessionStore.load(server) == token, Date() < until else { throw URLError(.cancelled) }
            var req = URLRequest(url: server.url.appending(path: path), timeoutInterval: min(5, max(0.1, until.timeIntervalSinceNow)))
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            req.setValue(origin, forHTTPHeaderField: "Origin")
            return req
        }
        do {
            let received = try await Self.drainInbox {
                try await server.send(request("api/v1/push/inbox"), expected: 200)
            } confirm: { chat, sequences in
                var req = try request("api/v1/chats/" + chat + "/receipts")
                req.httpMethod = "POST"
                req.httpBody = try JSONEncoder().encode(["delivered": sequences])
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
                _ = try await server.send(req, expected: 200)
            }
            return received ? .newData : .noData
        } catch { return .failed }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard matches, let account, let web, let url = web.url, connection?.server.allows(url) == true,
              let chat = Self.previewChat(notification.request.content.userInfo, binding:binding) else { return [] }
        let original = binding
        let result = try? await web.callAsyncJavaScript(
            "return await window.innerApplePreview?.({account,chat})",
            arguments:["account":account,"chat":chat], in:nil, in:.page)
        guard matches, original == binding, self.web === web, self.account == account else { return [] }
        return result as? Bool == true ? [.sound] : [.banner,.sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        pending = response.notification.request.content.userInfo
        route()
    }

    func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
        update(credentials.token, voip: true)
    }
    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        voip = nil
        if matches, let current = connection { Task { _ = try? await submit(current, nil) } }
    }

    func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                      for type: PKPushType, completion: @escaping () -> Void) {
        let candidate = Ring(payload.dictionaryPayload, binding: binding)
        let id = candidate?.id ?? UUID()
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: "Inner Circle")
        update.hasVideo = candidate?.video ?? false
        update.supportsHolding = false
        update.supportsDTMF = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        let accepted = candidate != nil && ring == nil
        if accepted { ring = candidate; grantUntil = .distantPast }
        provider.reportNewIncomingCall(with: id, update: update) { error in
            Task { @MainActor in
                completion()
                if error != nil {
                    if accepted && self.ring?.id == id { self.ring = nil }
                    return
                }
                guard accepted, let candidate, self.ring?.id == id else {
                    self.provider.reportCall(with: id, endedAt: Date(), reason: .unanswered)
                    return
                }
                while self.ring?.id == id && !self.answered {
                    if candidate.expires <= Date() { self.end(id,.unanswered); break }
                    let stopped = await self.noLongerRinging(candidate)
                    guard self.ring?.id == id, !self.answered else { return }
                    if stopped { self.end(id,.remoteEnded); break }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    private func noLongerRinging(_ call: Ring) async -> Bool {
        guard let origin = defaults.string(forKey:"apple.origin"), let server = Server(origin),
              let binding else { return true }
        var request = URLRequest(url:server.url.appending(path:"api/v1/push/check"), timeoutInterval:3)
        request.httpMethod = "POST"
        request.setValue(origin,forHTTPHeaderField:"Origin")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try? JSONEncoder().encode(["binding":binding,"chat":call.chat,"call":call.id.uuidString.lowercased()])
        do { _ = try await server.send(request,expected:204) }
        catch let error as URLError where error.code == .resourceUnavailable { return true }
        catch { return false }
        return false
    }

    private func end(_ id: UUID, _ reason: CXCallEndedReason) {
        guard ring?.id == id else { return }
        ring = nil
        answered = false
        provider.reportCall(with: id, endedAt: Date(), reason: reason)
    }

    private func control(_ call: Ring, _ action: String) async -> Bool {
        let until = action == "answer" ? min(call.expires, Date().addingTimeInterval(10)) : Date().addingTimeInterval(6)
        while Date() < until, ring?.id == call.id {
            if matches, let web, let url = web.url, connection?.server.allows(url) == true {
                let args: [String:Any] = ["chat":call.chat,"id":call.id.uuidString.lowercased(),"action":action,"video":call.video,"deadline":until.timeIntervalSince1970*1000]
                let state = try? await web.callAsyncJavaScript("return Date.now() < deadline ? window.innerIOSCall?.(chat,id,action,video) : 'failed'", arguments: args, in: nil, in: .page)
                switch state as? String {
                case "connected","connecting","ending","closed": return true
                case "inactive","failed": return false
                default: break
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    func providerDidReset(_ provider: CXProvider) {
        if let call = ring {
            Task { _ = await control(call, answered ? "hangup" : "dismiss"); ring = nil; answered = false }
        }
    }
    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        guard let call = ring, call.id == action.callUUID else { action.fail(); return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
        } catch { action.fail(); end(call.id,.failed); return }
        answered = true
        grantUntil = min(call.expires, Date().addingTimeInterval(10))
        Task {
            if await control(call,"answer"), ring?.id == call.id { action.fulfill() }
            else { action.fail(); end(call.id,.failed) }
        }
    }
    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard let call = ring, answered, call.id == action.callUUID else { action.fail(); return }
        Task {
            // CallKit may request mute while WebRTC is still opening the microphone.
            let deadline = min(action.timeoutDate, Date().addingTimeInterval(3))
            let args: [String:Any] = ["chat":call.chat, "id":call.id.uuidString.lowercased(),
                "command":action.isMuted ? "mute" : "unmute", "deadline":deadline.timeIntervalSince1970 * 1000]
            while Date() < deadline, answered, ring?.id == call.id, matches,
                  let web, let url = web.url, connection?.server.allows(url) == true {
                let result = try? await web.callAsyncJavaScript(
                    "return Date.now() < deadline ? window.innerIOSCall?.(chat,id,command) : null",
                    arguments: args, in: nil, in: .page)
                if let state = result as? [String:Any], let enabled = state["enabled"] as? Bool,
                   enabled == !action.isMuted, ring?.id == call.id, answered {
                    action.fulfill()
                    return
                }
                guard result as? String == "waiting" else { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
            action.fail()
        }
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard let call = ring, call.id == action.callUUID else { action.fulfill(); return }
        Task {
            _ = await control(call,answered ? "hangup" : "decline")
            if ring?.id == call.id { ring = nil; answered = false }
            action.fulfill()
        }
    }
}
