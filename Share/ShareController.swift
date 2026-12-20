import UIKit
import UniformTypeIdentifiers

final class ShareController: UIViewController {
    private let ru = Locale.preferredLanguages.first?.hasPrefix("ru") == true
    private let status = UILabel()
    private let save = UIButton(type:.system)
    private let close = UIButton(type:.system)
    private let spinner = UIActivityIndicatorView(style:.medium)
    private var operation: Progress?
    private var completed = false
    private var cancelled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle:.body)
        status.adjustsFontForContentSizeCategory = true
        status.text = ShareStatus.choose.text(ru)
        save.configuration = .filled()
        save.tintColor = .systemIndigo
        save.setTitle(ru ? "Сохранить черновик" : "Save draft", for:.normal)
        save.addTarget(self,action:#selector(importItem),for:.touchUpInside)
        close.setTitle(ru ? "Отмена" : "Cancel",for:.normal)
        close.addTarget(self,action:#selector(finish),for:.touchUpInside)
        let scroll = UIScrollView()
        let stack = UIStackView(arrangedSubviews:[status,spinner,save,close])
        stack.axis = .vertical
        stack.spacing = 16
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo:guide.topAnchor),scroll.bottomAnchor.constraint(equalTo:guide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo:guide.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:guide.trailingAnchor),
            stack.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor,constant:24),
            stack.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor,constant:-24),
            stack.centerXAnchor.constraint(equalTo:scroll.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor,constant:-40)
        ])
    }

    @objc private func finish() {
        cancelled = true
        operation?.cancel()
        if completed { extensionContext?.completeRequest(returningItems:nil) }
        else { extensionContext?.cancelRequest(withError:CocoaError(.userCancelled)) }
    }

    private func show(_ state: ShareStatus) {
        status.text = state.text(ru)
        status.textColor = [.failed,.tooLarge].contains(state) ? .systemRed : state == .saved ? .systemGreen : .label
        UIAccessibility.post(notification:.announcement,argument:status.text)
        if state == .importing { spinner.startAnimating() } else { spinner.stopAnimating() }
        save.isEnabled = state != .importing
        if state == .saved {
            completed = true
            save.isHidden = true
            close.setTitle(ru ? "Готово" : "Done",for:.normal)
        }
    }

    private nonisolated static func stage(_ data: Data, _ name: String, _ type: String, text: Bool) throws -> URL {
        let item = ShareDraft(id:UUID(),name:name,type:type,text:text,data:data,created:Date())
        try item.save()
        guard let root = ShareDraft.folder else { throw ShareStatus.failed }
        return root.appending(path:item.id.uuidString+".draft")
    }

    @objc private func importItem() {
        guard let input = extensionContext?.inputItems.first as? NSExtensionItem,
              let provider = input.attachments?.first else { show(.failed); return }
        show(.importing)
        let callback: (Result<URL,Error>) -> Void = { result in
            DispatchQueue.main.async {
                if self.cancelled {
                    if case let .success(file) = result { try? FileManager.default.removeItem(at:file) }
                    return
                }
                switch result {
                case .success: self.show(.saved)
                case .failure(let error): self.show(error as? ShareStatus ?? .failed)
                }
            }
        }
        let isFile = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        if !isFile && provider.canLoadObject(ofClass:NSURL.self) {
            operation = provider.loadObject(ofClass:NSURL.self) { object,_ in
                callback(Result {
                    guard let link = object as? URL, ["https","http"].contains(link.scheme?.lowercased() ?? "") else { throw ShareStatus.failed }
                    return try Self.stage(Data(link.absoluteString.utf8),"URL","text/plain",text:true)
                })
            }
        } else if !isFile && provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) && provider.canLoadObject(ofClass:NSString.self) {
            operation = provider.loadObject(ofClass:NSString.self) { object,_ in
                callback(Result {
                    guard let text = object as? String else { throw ShareStatus.failed }
                    return try Self.stage(Data(text.utf8),"Text","text/plain",text:true)
                })
            }
        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: { $0.conforms(to:.data) && !$0.conforms(to:.url) }) {
            operation = provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,_ in
                callback(Result { try Self.file(url,type) })
            }
        } else if isFile {
            operation = provider.loadItem(forTypeIdentifier:UTType.fileURL.identifier,options:nil) { item,_ in
                callback(Result {
                    let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation:$0,relativeTo:nil) }
                    let access = url?.startAccessingSecurityScopedResource()
                    defer { if access == true { url?.stopAccessingSecurityScopedResource() } }
                    return try Self.file(url,nil)
                })
            }
        } else { show(.failed) }
    }

    private nonisolated static func file(_ url: URL?, _ type: UTType?) throws -> URL {
        guard let url, url.isFileURL else { throw ShareStatus.failed }
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ShareStatus.failed }
        guard let count = values.fileSize, count <= ShareDraft.limit else { throw ShareStatus.tooLarge }
        let mime = (type ?? UTType(filenameExtension:url.pathExtension))?.preferredMIMEType ?? "application/octet-stream"
        return try stage(Data(contentsOf:url,options:.mappedIfSafe),url.lastPathComponent,mime,text:false)
    }
}
