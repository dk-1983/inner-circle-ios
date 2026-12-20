import SwiftUI
import WebKit

struct ShareInbox: View {
    let ru: Bool
    @Environment(\.scenePhase) private var phase
    @State private var item: URL?
    @State private var status = ShareStatus.ready
    @State private var percent: Int?
    @State private var job: Task<Void,Never>?

    var body: some View {
        VStack {
            if let item {
                Text(status.text(ru)).font(.footnote)
                    .foregroundStyle(status == .failed ? Color.red : Color.primary)
                    .accessibilityAddTraits(.updatesFrequently)
                HStack {
                    if job != nil {
                        if let percent {
                            ProgressView(value:Double(percent),total:100)
                            Text("\(percent)%")
                        } else { ProgressView() }
                        Button(ru ? "Отмена" : "Cancel") { job?.cancel() }
                    } else {
                        Button(ru ? "Вставить" : "Insert") {
                            job = Task { await insert(item) }
                        }.buttonStyle(.borderedProminent)
                        Button(ru ? "Удалить" : "Discard",role:.destructive) {
                            do { try FileManager.default.removeItem(at:item); refresh() }
                            catch { status = .failed }
                        }
                    }
                }
            }
        }
        .onAppear { refresh() }
        .onChange(of:phase) { _,next in if next == .active && job == nil { refresh() } }
        .onDisappear { job?.cancel() }
    }

    private func refresh() {
        item = ShareDraft.pending().first
        status = .ready
    }

    @MainActor private func insert(_ url: URL) async {
        status = .importing
        defer { percent = nil; job = nil }
        do {
            let draft = try await Task.detached { try ShareDraft.read(url) }.value
            try Task.checkCancellation()
            try await Alerts.shared.insert(draft) { percent = $0 }
            try FileManager.default.removeItem(at:url)
            refresh()
        } catch is CancellationError { status = .ready }
        catch { status = error as? ShareStatus ?? .failed }
    }
}
