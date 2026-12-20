import Foundation

enum ShareStatus: String, Error {
    case choose, importing, saved, failed, tooLarge, selectChat, ready, confirm
    func text(_ russian: Bool) -> String {
        switch self {
        case .choose: return russian ? "Сохранить в Inner как черновик? Получателя выберете в приложении." : "Save as a draft in Inner? Choose the recipient in the app."
        case .importing: return russian ? "Подготовка черновика…" : "Preparing draft…"
        case .saved: return russian ? "Откройте Inner Circle, выберите чат и нажмите «Вставить». Черновик доступен 24 часа." : "Open Inner Circle, choose a chat and tap Insert. The draft is available for 24 hours."
        case .failed: return russian ? "Не удалось открыть материал. Повторите попытку или проверьте доступ к общей папке." : "Cannot access item. Retry or check App Group access."
        case .tooLarge: return russian ? "Выберите файл до 32 МБ или короткий текст." : "Choose a file up to 32 MB or a short text."
        case .selectChat: return russian ? "Откройте чат с пустым полем сообщения и повторите." : "Open a chat with an empty composer and retry."
        case .ready: return russian ? "Черновик из меню «Поделиться»" : "Shared draft"
        case .confirm: return russian ? "Проверьте чат и нажмите «Отправить»." : "Check the chat and tap Send."
        }
    }
}

struct ShareDraft: Codable, Identifiable {
    let id: UUID
    let name: String
    let type: String
    let text: Bool
    let data: Data
    let created: Date
    static let limit = 32 * 1024 * 1024

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.store.v4rs.innercircle.shared")?.appending(path: "Drafts", directoryHint: .isDirectory)
    }

    func validate() throws {
        guard !data.isEmpty, !name.isEmpty, name == (name as NSString).lastPathComponent else { throw ShareStatus.failed }
        guard data.count <= Self.limit else { throw ShareStatus.tooLarge }
        if text {
            guard let value = String(data:data,encoding:.utf8), !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  value.utf16.count <= 4000 else { throw ShareStatus.tooLarge }
        }
    }

    func save() throws {
        try validate()
        guard var root = Self.folder else { throw ShareStatus.failed }
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(self).write(to:root.appending(path:id.uuidString+".draft"),options:[.atomic,.completeFileProtection])
    }

    static func pending() -> [URL] {
        guard let root = folder, let files = try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.creationDateKey]) else { return [] }
        return files.filter { url in
            guard url.pathExtension == "draft", UUID(uuidString:url.deletingPathExtension().lastPathComponent) != nil,
                  let date = try? url.resourceValues(forKeys:[.creationDateKey]).creationDate else { return false }
            if date.timeIntervalSinceNow < -86400 { try? FileManager.default.removeItem(at:url); return false }
            return true
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func read(_ url: URL) throws -> ShareDraft {
        let draft = try PropertyListDecoder().decode(Self.self,from:Data(contentsOf:url))
        guard draft.created.timeIntervalSinceNow >= -86400 else { throw ShareStatus.failed }
        try draft.validate()
        return draft
    }
}
