import CloudKit
import Combine
import Foundation
import WidgetKit

/// The app and widgets always read the local schedule. Only the app contacts iCloud.
@MainActor
final class ScheduleSync: ObservableObject {
    struct Conflict {
        let remote: TimerSettings
        let tag: String
    }

    // Absence of this device-local checkpoint means the user hasn't opted in.
    private struct Checkpoint: Codable {
        var account: String?
        var tag: String?
        var edited = false
    }

    private static let key = "daynighttimer.sync.v1"
    private static let signal = "scheduleChanged"
    @Published private var checkpoint: Checkpoint? {
        didSet {
            // Never resume an opt-in that couldn't verify its Apple Account.
            if let checkpoint, checkpoint.account != nil, let data = try? JSONEncoder().encode(checkpoint) {
                UserDefaults.standard.set(data, forKey: Self.key)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.key)
            }
        }
    }

    @Published private(set) var settings = TimerSettings.load()
    @Published private(set) var conflict: Conflict?
    @Published var stoppedReason: String?
    @Published private(set) var status = ""
    @Published private(set) var syncing = false
    var enabled: Bool { checkpoint != nil }

    private var observers = Set<AnyCancellable>()
    private var work: Task<Void, Never>?
    private var refreshRequested = false
    private var active = false

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            checkpoint = try? JSONDecoder().decode(Checkpoint.self, from: data)
        }
        let notifications = NotificationCenter.default
        notifications.publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.accountChanged() }
            .store(in: &observers)
        notifications.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncNow() }
            .store(in: &observers)
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active, enabled {
            NSUbiquitousKeyValueStore.default.synchronize()
            syncNow()
        }
    }

    func save(_ draft: TimerSettings, sync: Bool) {
        let updated = draft.validated
        let changed = updated != settings
        if !sync {
            disable()
        } else if !enabled {
            stoppedReason = nil
            checkpoint = Checkpoint()
            NSUbiquitousKeyValueStore.default.synchronize()
        }
        if changed {
            checkpoint?.edited = true
            apply(updated)
        }
        syncNow()
    }

    private func apply(_ value: TimerSettings) {
        guard value != settings else { return }
        value.save()
        settings = value
        WidgetCenter.shared.reloadAllTimelines()
    }

    func disable(message: String? = nil) {
        work?.cancel()
        syncing = false
        conflict = nil
        checkpoint = nil
        stoppedReason = message
        status = ""
    }

    private func accountChanged() {
        guard enabled else { return }
        guard checkpoint?.account != nil else {
            disable(message: "Apple Account changed. Turn sync on again to confirm your account.")
            return
        }
        work?.cancel()
        syncing = false
        conflict = nil
        syncNow()
    }

    func resolve(_ choice: Conflict, useCloud: Bool) {
        guard conflict?.tag == choice.tag else { return }
        conflict = nil
        checkpoint?.tag = choice.tag
        checkpoint?.edited = !useCloud
        if useCloud { apply(choice.remote) }
        syncNow()
    }

    func syncNow() {
        guard enabled, conflict == nil else { return }
        // Coalesce signals and edits during a fetch or save. Never overlap writes.
        if syncing {
            refreshRequested = true
            return
        }
        work?.cancel()
        syncing = true
        work = Task {
            var delay = 5.0
            while !Task.isCancelled && enabled && conflict == nil {
                refreshRequested = false
                syncing = true
                status = "Checking iCloud…"
                do {
                    try await exchange()
                    guard !Task.isCancelled else { return }
                    syncing = false
                    status = conflict == nil ? "Up to date" : "Choose a schedule when you close settings."
                    if !refreshRequested { return }
                } catch {
                    guard !Task.isCancelled else { return }
                    syncing = false
                    let cloudError = error as? CKError
                    if checkpoint?.account == nil {
                        disable(message: "Couldn’t verify your Apple Account. Check your connection and iCloud sign-in, then turn sync on again. Your schedule is saved on this device.")
                        return
                    }
                    switch cloudError?.code {
                    case .notAuthenticated:
                        status = "Sign in to iCloud on this device, then tap Sync Now."
                        return
                    case .quotaExceeded:
                        status = "iCloud storage is full. Your schedule is saved on this device."
                        return
                    case .serverRecordChanged:
                        // Fetch the winning revision before deciding which schedule to use.
                        status = "Checking for changes on another device…"
                    default:
                        status = "Couldn’t sync. Your schedule is saved on this device."
                    }
                    guard active, !(error is DecodingError) else { return }
                    let wait = max(delay, cloudError?.retryAfterSeconds ?? 0)
                    try? await Task.sleep(for: .seconds(wait))
                    guard active else { return }
                    delay = min(300, delay * 2)
                }
            }
        }
    }

    private func exchange() async throws {
        let container = CKContainer.default()
        let account = try await container.userRecordID().recordName
        try Task.checkCancellation()
        if let previous = checkpoint?.account, previous != account {
            disable(message: "Apple Account changed. To use this account, turn sync on again.")
            return
        }
        checkpoint?.account = account

        let database = container.privateCloudDatabase
        let id = CKRecord.ID(recordName: "schedule-v1")
        let record: CKRecord
        do {
            record = try await database.record(for: id)
        } catch let error as CKError where error.code == .unknownItem {
            try Task.checkCancellation()
            // Only seed an empty account. Respect removal of a previously synced record.
            guard checkpoint?.tag == nil else {
                disable(message: "The iCloud schedule was removed. Turn sync on to save it again.")
                return
            }
            record = CKRecord(recordType: "DayNightSchedule", recordID: id)
        }
        try Task.checkCancellation()
        guard let current = checkpoint else { return }
        if let tag = record.recordChangeTag {
            guard let data = record.encryptedValues["settings"] as? Data else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing schedule"))
            }
            let remote = try JSONDecoder().decode(TimerSettings.self, from: data)
            guard remote == remote.validated else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid schedule"))
            }
            let localChanges = current.edited || (current.tag == nil && settings != TimerSettings())
            if remote == settings || !localChanges {
                apply(remote)
                checkpoint = Checkpoint(account: account, tag: tag)
                return
            }
            if current.tag != tag {
                conflict = Conflict(remote: remote, tag: tag)
                return
            }
        }

        guard try await container.userRecordID().recordName == account else {
            try Task.checkCancellation()
            disable(message: "Apple Account changed. To use this account, turn sync on again.")
            return
        }
        try Task.checkCancellation()
        let sending = settings
        record.encryptedValues["settings"] = try JSONEncoder().encode(sending) as NSData
        let saved = try await database.save(record)
        try Task.checkCancellation()
        checkpoint = Checkpoint(account: account, tag: saved.recordChangeTag, edited: settings != sending)
        // A content-free signal lets another open timer refresh without polling or APNs.
        NSUbiquitousKeyValueStore.default.set(UUID().uuidString, forKey: Self.signal)
    }
}
