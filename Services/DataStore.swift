import Foundation
import SwiftUI

/// Trung tâm lưu trữ bền vững cho bản ghi, danh bạ, cài đặt và quản lý dung lượng
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published var records: [CallRecord] = []
    @Published var contacts: [ContactItem] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var storageWarningMessage: String?

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    // MARK: - Đường dẫn thư mục bền vững (Application Support & Documents)

    var documentsDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var recordingsDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent(settings.preferredStorageFolderName, isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    var avatarsDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent("Avatars", isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    var metadataDirectory: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("CallRecorderProData", isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    private var recordsFileURL: URL { metadataDirectory.appendingPathComponent("records.json") }
    private var contactsFileURL: URL { metadataDirectory.appendingPathComponent("contacts.json") }
    private var settingsFileURL: URL { metadataDirectory.appendingPathComponent("settings.json") }
    private var pendingCheckpointURL: URL { metadataDirectory.appendingPathComponent("pending_recording.json") }

    private init() {
        loadAll()
        recoverInterruptedRecordingIfNeeded()
        purgeExpiredTrash()
        checkAvailableDiskSpace()
    }

    private func ensureDirectoryExists(_ url: URL) {
        if !fileManager.fileExists(atPath: url.path) {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    // MARK: - Tải & Lưu dữ liệu

    func loadAll() {
        if let data = try? Data(contentsOf: settingsFileURL),
           let loadedSettings = try? decoder.decode(AppSettings.self, from: data) {
            settings = loadedSettings
        }
        if let data = try? Data(contentsOf: recordsFileURL),
           let loadedRecords = try? decoder.decode([CallRecord].self, from: data) {
            records = loadedRecords.sorted { $0.startTime > $1.startTime }
        }
        if let data = try? Data(contentsOf: contactsFileURL),
           let loadedContacts = try? decoder.decode([ContactItem].self, from: data) {
            contacts = loadedContacts.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        }
    }

    func saveRecords() {
        if let data = try? encoder.encode(records) {
            try? data.write(to: recordsFileURL, options: .atomic)
        }
    }

    func saveContacts() {
        if let data = try? encoder.encode(contacts) {
            try? data.write(to: contactsFileURL, options: .atomic)
        }
    }

    func saveSettings() {
        if let data = try? encoder.encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    // MARK: - Quản lý file âm thanh & Tên file chuẩn

    func audioURL(for record: CallRecord) -> URL {
        recordingsDirectory.appendingPathComponent(record.audioFileName)
    }

    func uniqueAudioFileName(
        date: Date,
        contactName: String,
        source: CallSource,
        fileExtension: String
    ) -> String {
        let baseName = VietnameseTextNormalizer.buildRecordingFileName(
            date: date,
            contactName: contactName,
            source: source,
            fileExtension: fileExtension
        )
        let stem = (baseName as NSString).deletingPathExtension
        let ext = (baseName as NSString).pathExtension

        var candidate = baseName
        var index = 2
        while fileManager.fileExists(atPath: recordingsDirectory.appendingPathComponent(candidate).path) {
            candidate = "\(stem)-\(index).\(ext)"
            index += 1
        }
        return candidate
    }

    // MARK: - CRUD Bản ghi

    func addRecord(_ record: CallRecord) {
        records.insert(record, at: 0)
        saveRecords()
        checkAvailableDiskSpace()
    }

    func updateRecord(_ updated: CallRecord) {
        if let idx = records.firstIndex(where: { $0.id == updated.id }) {
            records[idx] = updated
            saveRecords()
        }
    }

    func toggleFavorite(_ record: CallRecord) {
        var copy = record
        copy.isFavorite.toggle()
        updateRecord(copy)
    }

    func moveToTrash(_ record: CallRecord) {
        var copy = record
        copy.isDeleted = true
        copy.deletedAt = Date()
        updateRecord(copy)
    }

    func restoreFromTrash(_ record: CallRecord) {
        var copy = record
        copy.isDeleted = false
        copy.deletedAt = nil
        updateRecord(copy)
    }

    func permanentlyDelete(_ record: CallRecord) {
        let fileURL = audioURL(for: record)
        try? fileManager.removeItem(at: fileURL)
        records.removeAll { $0.id == record.id }
        saveRecords()
        checkAvailableDiskSpace()
    }

    func emptyTrash() {
        let trashed = records.filter { $0.isDeleted }
        for item in trashed {
            try? fileManager.removeItem(at: audioURL(for: item))
        }
        records.removeAll { $0.isDeleted }
        saveRecords()
        checkAvailableDiskSpace()
    }

    private func purgeExpiredTrash() {
        let days = max(1, settings.autoDeleteTrashDays)
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return }
        let expired = records.filter { $0.isDeleted && ($0.deletedAt ?? Date()) < cutoff }
        for item in expired {
            try? fileManager.removeItem(at: audioURL(for: item))
        }
        if !expired.isEmpty {
            records.removeAll { $0.isDeleted && ($0.deletedAt ?? Date()) < cutoff }
            saveRecords()
        }
    }

    // MARK: - Khôi phục bản ghi khi app bị đóng đột ngột

    func savePendingRecordingCheckpoint(_ record: CallRecord) {
        if let data = try? encoder.encode(record) {
            try? data.write(to: pendingCheckpointURL, options: .atomic)
        }
    }

    func clearPendingRecordingCheckpoint() {
        try? fileManager.removeItem(at: pendingCheckpointURL)
    }

    func recoverInterruptedRecordingIfNeeded() {
        guard let data = try? Data(contentsOf: pendingCheckpointURL),
              var pending = try? decoder.decode(CallRecord.self, from: data) else {
            return
        }
        let fileURL = audioURL(for: pending)
        if fileManager.fileExists(atPath: fileURL.path),
           let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
           let size = attrs[.size] as? Int64, size > 1024 {
            pending.fileSizeBytes = size
            pending.endTime = Date()
            if pending.notes.isEmpty {
                pending.notes = "Khôi phục tự động sau khi ứng dụng đóng đột ngột."
            }
            if !records.contains(where: { $0.id == pending.id }) {
                records.insert(pending, at: 0)
                saveRecords()
            }
        }
        clearPendingRecordingCheckpoint()
    }

    // MARK: - CRUD Danh bạ

    func upsertContact(_ contact: ContactItem) {
        var item = contact
        item.updatedAt = Date()
        if let idx = contacts.firstIndex(where: { $0.id == item.id }) {
            contacts[idx] = item
        } else {
            contacts.append(item)
        }
        contacts.sort { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        saveContacts()
    }

    func deleteContact(_ contact: ContactItem) {
        if let avatarName = contact.avatarImageFileName {
            try? fileManager.removeItem(at: avatarsDirectory.appendingPathComponent(avatarName))
        }
        contacts.removeAll { $0.id == contact.id }
        saveContacts()
    }

    func recordsForContact(_ contact: ContactItem) -> [CallRecord] {
        let contactPhones = Set(contact.phoneNumbers.map { VietnameseTextNormalizer.normalizePhone($0) }.filter { !$0.isEmpty })
        let normName = VietnameseTextNormalizer.normalize(contact.fullName)

        return activeRecords.filter { record in
            if record.contactId == contact.id { return true }
            let recPhone = VietnameseTextNormalizer.normalizePhone(record.phoneNumber)
            if !recPhone.isEmpty && contactPhones.contains(recPhone) { return true }
            if !normName.isEmpty && VietnameseTextNormalizer.normalize(record.contactName) == normName { return true }
            return false
        }
    }

    // MARK: - Thống kê Dashboard & Dung lượng

    var activeRecords: [CallRecord] {
        records.filter { !$0.isDeleted }
    }

    var trashedRecords: [CallRecord] {
        records.filter { $0.isDeleted }
    }

    var totalRecordingDuration: TimeInterval {
        activeRecords.reduce(0) { $0 + $1.duration }
    }

    var todayRecordsCount: Int {
        activeRecords.filter { Calendar.current.isDateInToday($0.startTime) }.count
    }

    var thisMonthRecordsCount: Int {
        let now = Date()
        let cal = Calendar.current
        let month = cal.component(.month, from: now)
        let year = cal.component(.year, from: now)
        return activeRecords.filter { $0.month == month && $0.year == year }.count
    }

    var totalUsedStorageBytes: Int64 {
        records.reduce(0) { $0 + $1.fileSizeBytes }
    }

    var availableDiskSpaceBytes: Int64 {
        if let values = try? documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            return capacity
        }
        if let attrs = try? fileManager.attributesOfFileSystem(forPath: documentsDirectory.path),
           let free = attrs[.systemFreeSize] as? Int64 {
            return free
        }
        return 0
    }

    @discardableResult
    func checkAvailableDiskSpace() -> Bool {
        let freeBytes = availableDiskSpaceBytes
        let threshold: Int64 = 200 * 1024 * 1024 // 200 MB
        if freeBytes > 0 && freeBytes < threshold {
            let formatted = ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)
            storageWarningMessage = "Dung lượng trống thấp (\(formatted)). Hãy dọn dẹp thùng rác hoặc sao lưu và xóa bớt bản ghi cũ."
            return false
        }
        storageWarningMessage = nil
        return true
    }
}
