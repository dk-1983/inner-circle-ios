import SwiftUI

@main
struct InnerCircleApp: App {
    @UIApplicationDelegateAdaptor(AlertDelegate.self) var alerts
    var body: some Scene {
        WindowGroup { ConnectionView().onOpenURL { ContactLinks.shared.receive($0) } }
    }
}

struct Connection: Identifiable {
    let id = UUID()
    let server: Server
    let token: String?
    let language: String
    var recovery = false
}

struct ConnectionView: View {
    @AppStorage("server") private var address = "ic.4vrs.store"
    @AppStorage("language") private var language = "auto"
    @State private var login = ""
    @State private var password = ""
    @State private var otp = ""
    @State private var secondStep = false
    @FocusState private var otpFocused: Bool
    @State private var busy = false
    @State private var message: Feedback?
    @State private var setup = false
    @State private var invitation = ""
    @State private var confirmation = ""
    @State private var remember = false
    @State private var lockedAccess = false
    @FocusState private var passwordFocused: Bool
    @State private var connection: Connection?
    @State private var disconnect = false
    @Environment(\.scenePhase) private var phase

    private var ru: Bool {
        language == "ru" || (language == "auto" && Locale.preferredLanguages.first?.hasPrefix("ru") == true)
    }

    var body: some View {
        Group {
            if let current = connection {
                VStack(spacing: 0) {
                    HStack {
                        Button { if current.recovery { connection = nil } else { disconnect = true } } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 40)
                        }.accessibilityLabel(ru ? "К выбору сервера" : "Choose server")
                        Text(current.server.url.absoluteString).font(.footnote).lineLimit(1)
                        Spacer()
                    }
                    if !current.recovery { ShareInbox(ru:ru).id(current.id) }
                    Messenger(connection: current, ru: ru) { recovered in
                        connection = nil
                        resetFields()
                        if let recovered {
                            login = recovered
                            message = .saved
                            passwordFocused = true
                        }
                    }.id(current.id)
                }
                .confirmationDialog(ru ? "Закрыть окно чатов?" : "Close messenger?", isPresented: $disconnect, titleVisibility: .visible) {
                    Button(ru ? "Закрыть" : "Close", role: .destructive) {
                        Alerts.shared.disconnect()
                        SessionStore.clear(current.server)
                        connection = nil
                        remember = false
                    }
                    Button(ru ? "Отмена" : "Cancel", role: .cancel) {}
                } message: {
                    Text(ru ? "Чтобы завершить сеанс на сервере, сначала выберите «Выйти» в меню чатов." : "To end the server session, sign out in the chat menu first.")
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Language", selection: $language) {
                            Text(ru ? "Авто" : "Auto").tag("auto")
                            Text("English").tag("en")
                            Text("Русский").tag("ru")
                        }.pickerStyle(.segmented)
                        HStack {
                            Image(systemName: "circle.circle").font(.largeTitle).foregroundStyle(.indigo)
                            Text("Inner Circle").font(.largeTitle.bold())
                        }.padding(.top, 24)
                        Text(ru ? "Сервер Inner" : "Inner server").font(.headline)
                        TextField("ic.4vrs.store", text: $address).keyboardType(.URL)
                        TextField(ru ? "Логин" : "Username", text: $login).textContentType(.username)
                        if setup {
                            SecureField(ru ? "Код или ссылка для регистрации" : "Registration code or link", text: $invitation)
                                .textContentType(.oneTimeCode)
                            notice(.rules)
                        }
                        if message == .saved { notice(.saved) }
                        SecureField(ru ? "Пароль" : "Password", text: $password)
                            .textContentType(setup ? .newPassword : .password)
                            .focused($passwordFocused)
                        if setup {
                            SecureField(ru ? "Повторите пароль" : "Confirm password", text: $confirmation)
                                .textContentType(.newPassword)
                        } else {
                            Toggle(ru ? "Запомнить меня на 30 дней" : "Remember me for 30 days", isOn: $remember)
                                .onChange(of: remember) { _, value in if !value { lockedAccess = false } }
                            if remember {
                                Toggle(ru ? "Фоновый доступ при блокировке" : "Background access while locked", isOn: $lockedAccess)
                                Text(ru ? "После первой разблокировки Inner сможет использовать сохранённую сессию для звонков и сообщений даже при заблокированном экране. Чтобы отменить доступ, выйдите из аккаунта." : "After the first unlock, Inner can use your saved session for calls and messages even while locked. Sign out to revoke access.")
                                    .font(.footnote)
                            }
                        }
                        if secondStep {
                            SecureField(ru ? "Код из приложения или резервный код" : "Authenticator or recovery code", text: $otp)
                                .textContentType(.oneTimeCode)
                                .focused($otpFocused)
                            Button(ru ? "Отмена" : "Cancel") { resetFields(); passwordFocused = true }
                        }
                        if let message, message != .saved { notice(message) }
                        Button { connect(web: false) } label: {
                            Text(setup ? (ru ? "Сохранить пароль" : "Set password") : (ru ? "Войти" : "Sign in"))
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                            .disabled(login.isEmpty || password.isEmpty || (secondStep && otp.isEmpty) || (setup && (invitation.isEmpty || confirmation.isEmpty)))
                        Button(setup ? (ru ? "Вернуться ко входу" : "Back to sign in") :
                                (ru ? "Первый вход по приглашению" : "First sign-in with invitation")) {
                            setup.toggle()
                            resetFields()
                        }
                        if !setup {
                            Button(ru ? "Забыли пароль?" : "Forgot password?") {
                                guard let server = Server(address) else { message = .invalidServer; return }
                                resetFields()
                                connection = Connection(server: server, token: nil, language: language, recovery: true)
                            }
                            Button(ru ? "Другие способы входа" : "Other sign-in options") { connect(web: true) }
                        }
                        if busy { ProgressView() }
                        Text("Inner Circle · " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(24).frame(maxWidth: 480).disabled(busy)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .textFieldStyle(.roundedBorder).controlSize(.large)
                        .onChange(of: address) { _, _ in resetFields() }
                        .onChange(of: login) { _, _ in message = nil; secondStep = false; otp = "" }
                }
            }
        }.tint(.indigo)
        .task { await restore() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if connection == nil && login.isEmpty && password.isEmpty && !setup { Task { await restore() } }
        }
        .overlay { if phase == .background { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    }

    private func notice(_ item: Feedback) -> some View {
        Text(item.text(ru)).font(.callout).padding(10)
            .background(item.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .leading) { Rectangle().fill(item.color).frame(width: 3) }
    }

    private func resetFields() {
        secondStep = false
        otp = ""
        password = ""
        confirmation = ""
        invitation = ""
        remember = false
        lockedAccess = false
        message = nil
    }

    @MainActor private func restore() async {
        guard connection == nil, !busy, let server = Server(address),
              let token = SessionStore.load(server) else { return }
        busy = true
        defer { busy = false }
        do {
            try await server.validate(token)
            connection = Connection(server: server, token: token, language: language)
        } catch Feedback.invalidLogin {
            SessionStore.clear(server)
            message = .expired
        } catch {
            message = .unavailable
        }
    }

    private func connect(web: Bool) {
        guard !busy else { return }
        guard let server = Server(address) else {
            message = .invalidServer
            return
        }
        if setup {
            guard password == confirmation else { message = .mismatch; return }
            guard password.unicodeScalars.count >= 15, password.utf8.count <= 72 else { message = .rules; return }
        }
        message = nil
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let username = login.trimmingCharacters(in: .whitespacesAndNewlines)
                if setup {
                    try await server.setup(login: username, password: password, invitation: invitation)
                    resetFields()
                    setup = false
                    busy = false
                    message = .saved
                    passwordFocused = true
                    return
                }
                var token: String?
                if !web {
                    let data = try await server.signIn(login: username, password: password, remember: remember, otp: otp.trimmingCharacters(in: .whitespacesAndNewlines))
                    token = try Server.token(data)
                    if remember { try SessionStore.save(data, for: server, lockedAccess: lockedAccess) }
                    else { SessionStore.clear(server) }
                }
                resetFields()
                connection = Connection(server: server, token: token, language: language)
            } catch let failure as Feedback {
                otp = ""
                secondStep = failure == .otpRequired || failure == .otpInvalid
                otpFocused = secondStep
                message = failure
            } catch {
                otp = ""
                message = .unavailable
            }
        }
    }
}
