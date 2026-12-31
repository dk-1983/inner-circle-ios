import SwiftUI

enum Feedback: Error {
    case rules, saved, invalidServer, invitation, mismatch, invalidLogin, conflict, unavailable, busy, storage, expired

    case otpRequired, otpInvalid

    static func failure(_ status: Int, setup: Bool, code: String? = nil) -> Feedback {
        if status == 403 && !setup {
            if code == "auth.otp_required" { return .otpRequired }
            if code == "auth.otp_invalid" { return .otpInvalid }
        }
        switch status {
        case 400, 401: return setup ? .invitation : .invalidLogin
        case 403: return .invalidServer
        case 409: return .conflict
        case 429: return .busy
        default: return .unavailable
        }
    }

    var color: Color {
        switch self {
        case .rules, .otpRequired: return .blue
        case .saved: return .green
        case .busy, .expired, .storage: return .orange
        default: return .red
        }
    }

    func text(_ ru: Bool) -> String {
        switch self {
        case .rules: return ru ? "От 15 символов до 72 байт в UTF-8." : "Use at least 15 characters and at most 72 UTF-8 bytes."
        case .saved: return ru ? "Пароль сохранён. Введите новый пароль, чтобы войти." : "Password saved. Enter your new password to sign in."
        case .invalidServer: return ru ? "Проверьте HTTPS-адрес сервера." : "Check the HTTPS server address."
        case .invitation: return ru ? "Проверьте сервер, логин и приглашение. Возможно, код устарел или уже использован." : "Check the server, username and invitation. The code may have expired or already been used."
        case .mismatch: return ru ? "Пароли не совпадают." : "Passwords do not match."
        case .otpRequired: return ru ? "Введите код приложения или резервный код. Отмена вернёт к вводу пароля." : "Enter an authenticator or recovery code. Cancel to return to your password."
        case .otpInvalid: return ru ? "Код неверный или уже использован. Введите новый код." : "Invalid or used code. Enter a new code."
        case .invalidLogin: return ru ? "Проверьте логин и пароль." : "Check your username and password."
        case .conflict: return ru ? "Логин занят или пароль уже задан. Попробуйте войти." : "Username taken or password already set. Try signing in."
        case .unavailable: return ru ? "Проверьте сервер и сеть. Если регистрация прервалась, попробуйте войти." : "Check the server and network. If setup was interrupted, try signing in."
        case .busy: return ru ? "Слишком много попыток. Повторите через минуту." : "Too many attempts. Try again in a minute."
        case .storage: return ru ? "Не удалось запомнить вход. Повторите без сохранения." : "Unable to remember this session. Try signing in without saving."
        case .expired: return ru ? "Сеанс завершён. Войдите снова." : "Session ended. Sign in again."
        }
    }
}
