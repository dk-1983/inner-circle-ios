import SwiftUI

@main
struct InnerCircleApp: App {
    var body: some Scene {
        WindowGroup { ConnectionView() }
    }
}

struct Connection: Identifiable {
    let id = UUID()
    let server: Server
    let token: String?
    let language: String
}

struct ConnectionView: View {
    @AppStorage("server") private var address = "ic.4vrs.store"
    @AppStorage("language") private var language = "auto"
    @State private var login = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""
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
                        Button { disconnect = true } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 40)
                        }.accessibilityLabel(ru ? "К выбору сервера" : "Choose server")
                        Text(current.server.url.absoluteString).font(.footnote).lineLimit(1)
                        Spacer()
                    }
                    Messenger(connection: current, ru: ru).id(current.id)
                }
                .confirmationDialog(ru ? "Закрыть окно чатов?" : "Close messenger?", isPresented: $disconnect, titleVisibility: .visible) {
                    Button(ru ? "Закрыть" : "Close", role: .destructive) { connection = nil }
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
                        SecureField(ru ? "Пароль" : "Password", text: $password).textContentType(.password)
                        if !error.isEmpty { Text(error).foregroundStyle(.red) }
                        Button { connect(web: false) } label: {
                            Text(ru ? "Войти" : "Sign in").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                            .disabled(login.isEmpty || password.isEmpty)
                        Button(ru ? "Другие способы входа" : "Other sign-in options") { connect(web: true) }
                        if busy { ProgressView() }
                        Text("Inner Circle · " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(24).frame(maxWidth: 480).disabled(busy)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .textFieldStyle(.roundedBorder).controlSize(.large)
                        .onChange(of: address) { _, _ in password = ""; error = "" }
                }
            }
        }.tint(.indigo)
        .overlay { if phase == .background { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    }

    private func connect(web: Bool) {
        guard !busy else { return }
        guard let server = Server(address) else {
            error = ru ? "Укажите домен HTTPS без пути." : "Enter an HTTPS server without a path."
            return
        }
        error = ""
        busy = true
        Task { @MainActor in
            defer { busy = false; password = "" }
            do {
                let token = web ? nil : try await server.signIn(login: login.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                connection = Connection(server: server, token: token, language: language)
            } catch let failure as URLError where failure.code == .userAuthenticationRequired {
                error = ru ? "Проверьте логин и пароль." : "Check your username and password."
            } catch {
                self.error = ru ? "Не удалось войти. Проверьте адрес сервера и сеть." : "Sign-in failed. Check the server and network."
            }
        }
    }
}