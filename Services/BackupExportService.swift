import Foundation
import UIKit

/// Dịch vụ xuất bản ghi (M4A, CSV, TXT), chia sẻ AirDrop/Files và Sao lưu/Khôi phục toàn bộ dữ liệu
@MainActor
final class BackupExportService {
    static let shared = BackupExportService()
    private init() {}

    struct FullBackupManifest: Codable {
        let version: Int
        let createdAt: Date
        let appVersion: String
        let records: [CallRecord]
        let contacts: [ContactItem]
        let settings: AppSettings
    }

    // MARK: - Xuất file âm thanh gốc (hỗ trợ giải mã tạm thời nếu file đang mã hóa)

    func prepareShareableAudioURL(for record: CallRecord, dataStore: DataStore) throws -> URL {
        let sourceURL = dataStore.audioURL(for: record)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw NSError(domain: "BackupExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy tệp âm thanh."])
        }

        let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("CRP_Export", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let destURL = exportDir.appendingPathComponent(record.audioFileName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }

        if record.isEncrypted {
            let encryptedData = try Data(contentsOf: sourceURL)
            let plainData = try SecurityService.shared.decryptData(encryptedData)
            try plainData.write(to: destURL, options: .atomic)
        } else {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
        }
        return destURL
    }

    // MARK: - Xuất danh sách dưới dạng CSV (UTF-8 BOM cho Excel tiếng Việt)

    func exportCSV(records: [CallRecord]) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var lines: [String] = []
        lines.append("TenLienHe,SoDienThoai,Zalo,Facebook,NguonCuocGoi,BatDau,KetThuc,ThoiLuongGiay,NhanPhanLoai,GhiChu,TomTatAI,TenFile")

        for r in records {
            let fields = [
                r.contactName,
                r.phoneNumber,
                r.zaloName,
                r.facebookName,
                r.callSource.displayName,
                formatter.string(from: r.startTime),
                formatter.string(from: r.endTime),
                String(format: "%.1f", r.duration),
                r.tags.joined(separator: "; "),
                r.notes,
                r.summary,
                r.audioFileName
            ].map { escapeCSV($0) }
            lines.append(fields.joined(separator: ","))
        }

        let csvContent = "\u{FEFF}" + lines.joined(separator: "\n")
        let fileName = "CallRecorderPro_DanhSach_\(Int(Date().timeIntervalSince1970)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try csvContent.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func escapeCSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    // MARK: - Xuất nội dung Speech-to-Text thành file TXT

    func exportTranscriptTXT(record: CallRecord) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "dd/MM/yyyy HH:mm"

        let content = """
        CALL RECORDER PRO - BẢN CHÉP LỜI CUỘC GỌI
        ========================================
        Liên hệ: \(record.displayTitle)
        Số điện thoại: \(record.phoneNumber.isEmpty ? "Không có" : record.phoneNumber)
        Zalo: \(record.zaloName.isEmpty ? "Không có" : record.zaloName)
        Facebook: \(record.facebookName.isEmpty ? "Không có" : record.facebookName)
        Nguồn cuộc gọi: \(record.callSource.displayName)
        Thời gian: \(formatter.string(from: record.startTime)) (Thời lượng: \(record.formattedDuration))
        Chủ đề: \(record.detectedTopics.isEmpty ? "Chưa phân loại" : record.detectedTopics.joined(separator: ", "))
        ----------------------------------------
        TÓM TẮT AI:
        \(record.summary.isEmpty ? "(Chưa có tóm tắt)" : record.summary)
        ----------------------------------------
        NỘI DUNG CHUYỂN GIỌNG NÓI THÀNH VĂN BẢN:
        \(record.transcript.isEmpty ? "(Chưa có nội dung văn bản)" : record.transcript)
        ----------------------------------------
        GHI CHÚ:
        \(record.notes.isEmpty ? "(Không có ghi chú)" : record.notes)
        """

        let safeBase = (record.audioFileName as NSString).deletingPathExtension
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeBase)_Transcript.txt")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Sao lưu & Khôi phục toàn bộ dữ liệu

    func createFullBackupFolder(dataStore: DataStore) throws -> URL {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let folderName = "CallRecorderPro_Backup_\(dateFormatter.string(from: Date()))"
        let backupRoot = FileManager.default.temporaryDirectory.appendingPathComponent(folderName, isDirectory: true)
        let audioDestDir = backupRoot.appendingPathComponent("Audio", isDirectory: true)

        if FileManager.default.fileExists(atPath: backupRoot.path) {
            try FileManager.default.removeItem(at: backupRoot)
        }
        try FileManager.default.createDirectory(at: audioDestDir, withIntermediateDirectories: true)

        let manifest = FullBackupManifest(
            version: 1,
            createdAt: Date(),
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0",
            records: dataStore.records,
            contacts: dataStore.contacts,
            settings: dataStore.settings
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: backupRoot.appendingPathComponent("manifest.json"), options: .atomic)

        for record in dataStore.records {
            let src = dataStore.audioURL(for: record)
            if FileManager.default.fileExists(atPath: src.path) {
                let dst = audioDestDir.appendingPathComponent(record.audioFileName)
                if record.isEncrypted {
                    if let enc = try? Data(contentsOf: src),
                       let plain = try? SecurityService.shared.decryptData(enc) {
                        try? plain.write(to: dst, options: .atomic)
                    }
                } else {
                    try? FileManager.default.copyItem(at: src, to: dst)
                }
            }
        }

        // Đóng gói thành file .json + folder hoặc trả về manifest JSON tự chứa khi cần chọn 1 file
        return backupRoot
    }

    /// Tạo file sao lưu đơn lẻ (.crpbackup) chứa toàn bộ metadata + audio base64 để dễ dàng chia sẻ qua AirDrop / iCloud Drive
    func createSingleFileBackup(dataStore: DataStore) throws -> URL {
        struct AudioEntry: Codable {
            let fileName: String
            let base64Data: String
        }
        struct PortableBackup: Codable {
            let manifest: FullBackupManifest
            let audioFiles: [AudioEntry]
        }

        var audioEntries: [AudioEntry] = []
        for record in dataStore.records {
            let src = dataStore.audioURL(for: record)
            guard FileManager.default.fileExists(atPath: src.path),
                  let rawData = try? Data(contentsOf: src) else { continue }
            let finalData: Data
            if record.isEncrypted, let plain = try? SecurityService.shared.decryptData(rawData) {
                finalData = plain
            } else {
                finalData = rawData
            }
            audioEntries.append(AudioEntry(fileName: record.audioFileName, base64Data: finalData.base64EncodedString()))
        }

        let manifest = FullBackupManifest(
            version: 1,
            createdAt: Date(),
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0",
            records: dataStore.records,
            contacts: dataStore.contacts,
            settings: dataStore.settings
        )
        let portable = PortableBackup(manifest: manifest, audioFiles: audioEntries)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(portable)

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm"
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("CallRecorderPro_Backup_\(df.string(from: Date())).crpbackup")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    /// Khôi phục từ file .crpbackup (merge thông minh, không làm mất dữ liệu hiện có)
    func restoreFromBackupFile(url: URL, dataStore: DataStore) throws -> (restoredRecords: Int, restoredContacts: Int) {
        struct AudioEntry: Codable {
            let fileName: String
            let base64Data: String
        }
        struct PortableBackup: Codable {
            let manifest: FullBackupManifest
            let audioFiles: [AudioEntry]
        }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let portable = try decoder.decode(PortableBackup.self, from: data)

        let audioMap = Dictionary(uniqueKeysWithValues: portable.audioFiles.map { ($0.fileName, $0.base64Data) })

        var restoredRecCount = 0
        for var rec in portable.manifest.records {
            if !dataStore.records.contains(where: { $0.id == rec.id }) {
                if let b64 = audioMap[rec.audioFileName], let audioData = Data(base64Encoded: b64) {
                    let dest = dataStore.recordingsDirectory.appendingPathComponent(rec.audioFileName)
                    if dataStore.settings.encryptSensitiveFiles,
                       let enc = try? SecurityService.shared.encryptData(audioData) {
                        try? enc.write(to: dest, options: .atomic)
                        rec.isEncrypted = true
                    } else {
                        try? audioData.write(to: dest, options: .atomic)
                        rec.isEncrypted = false
                    }
                }
                dataStore.records.append(rec)
                restoredRecCount += 1
            }
        }
        dataStore.records.sort { $0.startTime > $1.startTime }
        dataStore.saveRecords()

        var restoredContactCount = 0
        for contact in portable.manifest.contacts {
            if !dataStore.contacts.contains(where: { $0.id == contact.id }) {
                dataStore.contacts.append(contact)
                restoredContactCount += 1
            }
        }
        dataStore.contacts.sort { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        dataStore.saveContacts()

        return (restoredRecCount, restoredContactCount)
    }
}
