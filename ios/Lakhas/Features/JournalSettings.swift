import LakhasKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit

private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ServerError.badResponse }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct JournalSettings: View {
    @Environment(AccountModel.self) private var account
    @Environment(\.modelContext) private var context
    @State private var copies: [JournalBackup.Snapshot] = []
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmErase = false
    @State private var pending: JournalArchive?
    @State private var status: LocalizedStringKey?
    @State private var busy = false
    @AppStorage("dailyJournalOwner") private var owner = ""

    var body: some View {
        Form {
            if let session = account.session {
                Section {
                    Toggle("settings.dailyCopy", isOn: Binding(get: { owner == session.userId },
                        set: { owner = $0 ? session.userId : "" }))
                    Button("settings.backNow") {
                        perform { backup in
                            try await backup.save(JournalArchive(context: context))
                            copies = try await backup.list()
                            UserDefaults.standard.set(DayKey.make(.now), forKey: "lastJournal." + session.userId)
                        }
                    }
                    Button("settings.export") {
                        perform { backup in
                            let sealed = try SealedJournal(JournalArchive(context: context), key: backup.key)
                            document = BackupDocument(data: try JSONEncoder().encode(sealed))
                            exporting = true
                        }
                    }
                    Button("settings.import") { importing = true }
                } footer: { Text("settings.copyInfo") }
                Section("settings.restore") {
                    ForEach(copies) { copy in
                        Button { perform { backup in pending = try await backup.load(copy) } } label: {
                            Text(Date(timeIntervalSince1970: Double(copy.completed) / 1000), format: .dateTime.day().month().year().hour().minute())
                        }
                    }
                    Button("settings.reloadCopies") { perform { copies = try await $0.list() } }
                }
            } else {
                NavigationLink("account.title") { AccountView() }
                Text("settings.copyInfo")
            }
            if busy { ProgressView() }
            if let status { Text(status) }
            Section {
                Button("settings.eraseLocal", role: .destructive) { confirmErase = true }
            } footer: { Text("settings.eraseInfo") }
        }
        .disabled(busy)
        .navigationTitle("settings.backup")
        .task(id: account.session?.userId) {
            copies = []
            pending = nil
            status = nil
            guard account.isSignedIn else { return }
            do { copies = try await JournalBackup(service: account.service).list() }
            catch { status = "settings.copyError" }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Lakhas") { result in
            if case .failure = result { status = "settings.copyError" }
            document = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 10_000_000 else {
                    throw ServerError.badResponse
                }
                let backup = try JournalBackup(service: account.service)
                pending = try JSONDecoder().decode(SealedJournal.self, from: Data(contentsOf: url)).open(key: backup.key)
            } catch { status = "settings.copyError" }
        }
        .confirmationDialog("settings.replaceInfo", isPresented: Binding(get: { pending != nil },
            set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { archive in
                Button("settings.restore", role: .destructive) {
                    do { try archive.restore(in: context); status = "settings.copyDone" }
                    catch { status = "settings.copyError" }
                }
        }
        .confirmationDialog("settings.eraseInfo", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("settings.eraseLocal", role: .destructive) { erase() }
        }
    }

    private func perform(_ work: @escaping @MainActor (JournalBackup) async throws -> Void) {
        busy = true
        status = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                try await work(JournalBackup(service: account.service))
                if pending == nil && !exporting { status = "settings.copyDone" }
            } catch { status = "settings.copyError" }
        }
    }

    private func erase() {
        do {
            try JournalArchive.erase(in: context, includingUsage: true)
            try context.save()
        } catch { context.rollback(); status = "settings.copyError"; return }
        let location = AppGroupResolver.resolve()
        for url in [MealPhotoStore().directory, PendingImportQueue(location: location).directory,
                    location.directory.appendingPathComponent("AICache"), DailySnapshot.url] {
            try? FileManager.default.removeItem(at: url)
        }
        AIKeyStore().deleteAll()
        AIDiagnosticsStore.clear()
        account.service.store.clear()
        account.reload()
        if let bundle = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: bundle) }
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct JournalTasks: View {
    @Environment(AccountModel.self) private var account
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @AppStorage("dailyJournalOwner") private var owner = ""
    @State private var offer = false

    var body: some View {
        Color.clear.task(id: account.session?.userId) {
            guard let user = account.session?.userId, !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
            let flag = "checkedJournal." + user
            guard !UserDefaults.standard.bool(forKey: flag) else { return }
            do {
                let copies = try await JournalBackup(service: account.service).list()
                guard !Task.isCancelled else { return }
                UserDefaults.standard.set(true, forKey: flag)
                offer = !copies.isEmpty
            } catch { return }
        }
        .sheet(isPresented: $offer) { NavigationStack { JournalSettings() } }
        .task(id: phase == .active && account.session?.userId == owner && !owner.isEmpty) {
            guard phase == .active, account.session?.userId == owner, !owner.isEmpty else { return }
            let key = "lastJournal." + owner
            guard UserDefaults.standard.string(forKey: key) != DayKey.make(.now) else { return }
            do {
                try await JournalBackup(service: account.service).save(JournalArchive(context: context))
                UserDefaults.standard.set(DayKey.make(.now), forKey: key)
            } catch { return }
        }
    }
}
