import Foundation
import SwiftUI

// MARK: - Nguồn cuộc gọi & Phương thức ghi âm

/// Nguồn cuộc gọi được phân loại trong ứng dụng
enum CallSource: String, Codable, CaseIterable, Identifiable {
    case microphone = "Micro"
    case sim = "SIM"
    case zalo = "Zalo"
    case messenger = "Messenger"
    case voip = "VoIP"
    case imported = "Nhập file"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .microphone: return "Micro trực tiếp"
        case .sim: return "Cuộc gọi SIM"
        case .zalo: return "Cuộc gọi Zalo"
        case .messenger: return "Facebook Messenger"
        case .voip: return "Cuộc gọi VoIP khác"
        case .imported: return "File nhập ngoài"
        }
    }

    var fileSlug: String {
        switch self {
        case .microphone: return "Micro"
        case .sim: return "SIM"
        case .zalo: return "Zalo"
        case .messenger: return "Messenger"
        case .voip: return "VoIP"
        case .imported: return "NhapFile"
        }
    }

    var iconName: String {
        switch self {
        case .microphone: return "mic.fill"
        case .sim: return "phone.fill"
        case .zalo: return "message.fill"
        case .messenger: return "bubble.left.and.bubble.right.fill"
        case .voip: return "waveform.circle.fill"
        case .imported: return "square.and.arrow.down.fill"
        }
    }

    var badgeColor: Color {
        switch self {
        case .microphone: return Color(hex: "00B8A9")
        case .sim: return Color(hex: "1D63DC")
        case .zalo: return Color(hex: "0068FF")
        case .messenger: return Color(hex: "0084FF")
        case .voip: return Color(hex: "6366F1")
        case .imported: return Color(hex: "64748B")
        }
    }

    /// Cho biết iOS có cho phép thu âm luồng âm thanh nội bộ của nguồn này hay không
    var supportsInternalSystemCapture: Bool {
        switch self {
        case .microphone, .imported:
            return true
        case .sim, .zalo, .messenger, .voip:
            return false
        }
    }

    /// Giải thích kỹ thuật minh bạch về khả năng hỗ trợ trên iOS
    var capabilitySummary: String {
        switch self {
        case .microphone:
            return "Hỗ trợ đầy đủ trên iOS qua AVFoundation (có thể ghi nền khi được cấp quyền Micro)."
        case .sim:
            return "iOS không cấp API thu âm nội bộ cuộc gọi SIM. Giải pháp: Ghi qua Micro khi bật loa ngoài (với sự đồng ý) hoặc nhập bản ghi từ iOS/Files."
        case .zalo:
            return "iOS Sandbox chặn thu âm nội bộ ứng dụng khác. Giải pháp: Ghi qua Micro (loa ngoài) hoặc nhập file âm thanh."
        case .messenger:
            return "iOS Sandbox chặn thu âm nội bộ ứng dụng khác. Giải pháp: Ghi qua Micro (loa ngoài) hoặc nhập file âm thanh."
        case .voip:
            return "Ứng dụng VoIP bên thứ ba bị cô lập bởi Sandbox iOS. Giải pháp: Ghi qua Micro (loa ngoài) hoặc nhập file."
        case .imported:
            return "Hỗ trợ nhập trực tiếp M4A, MP3, WAV, CAF từ Files, Voice Memos hoặc AirDrop."
        }
    }
}

/// Chế độ thu âm thực tế
enum CaptureMethod: String, Codable, CaseIterable, Identifiable {
    case microphone = "Micro trực tiếp"
    case speakerphoneMic = "Micro + Loa ngoài"
    case internalAttempt = "Thu âm nội bộ hệ thống"
    case importedFile = "Nhập từ tệp"

    var id: String { rawValue }
}

/// Trạng thái ghi âm rõ ràng theo yêu cầu
enum RecordingStatus: Equatable {
    case idle
    case recording
    case paused
    case completed
    case unsupportedSource(String)
    case error(String)

    var title: String {
        switch self {
        case .idle: return "Sẵn sàng ghi âm"
        case .recording: return "Đang ghi âm"
        case .paused: return "Đang tạm dừng"
        case .completed: return "Đã hoàn thành"
        case .unsupportedSource: return "Không hỗ trợ ghi âm nguồn âm thanh này"
        case .error: return "Lỗi ghi âm"
        }
    }

    var isActive: Bool {
        switch self {
        case .recording, .paused: return true
        default: return false
        }
    }
}

// MARK: - Cài đặt chất lượng & định dạng

enum RecordingQuality: String, Codable, CaseIterable, Identifiable {
    case standard = "Tiêu chuẩn (64 kbps)"
    case high = "Cao (128 kbps)"
    case studio = "Studio (256 kbps)"

    var id: String { rawValue }

    var sampleRate: Double {
        switch self {
        case .standard: return 22050
        case .high: return 44100
        case .studio: return 48000
        }
    }

    var bitRate: Int {
        switch self {
        case .standard: return 64_000
        case .high: return 128_000
        case .studio: return 256_000
        }
    }
}

enum AudioFormatOption: String, Codable, CaseIterable, Identifiable {
    case m4a = "M4A (AAC)"
    case wav = "WAV (PCM)"
    case caf = "CAF (Apple)"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .m4a: return "m4a"
        case .wav: return "wav"
        case .caf: return "caf"
        }
    }
}

enum AppAppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system = "Theo hệ thống"
    case light = "Giao diện Sáng"
    case dark = "Giao diện Tối"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Đánh dấu đoạn âm thanh quan trọng

struct AudioBookmark: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: TimeInterval
    var title: String
    var note: String = ""
    var isAutoAI: Bool = false
    var createdAt: Date = Date()
}

// MARK: - Bản ghi cuộc gọi

struct CallRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var contactId: UUID?
    var contactName: String
    var phoneNumber: String
    var zaloName: String
    var facebookName: String
    var callSource: CallSource
    var captureMethod: CaptureMethod
    var startTime: Date
    var endTime: Date
    var duration: TimeInterval
    var notes: String
    var tags: [String]
    var audioFileName: String
    var fileSizeBytes: Int64
    var audioFormat: String
    var sampleRate: Int
    var bitRate: Int
    var isFavorite: Bool = false
    var isEncrypted: Bool = false
    var isHiddenInPreview: Bool = false
    var isDeleted: Bool = false
    var deletedAt: Date? = nil
    var transcript: String = ""
    var summary: String = ""
    var detectedTopics: [String] = []
    var bookmarks: [AudioBookmark] = []

    // Các trường Ngày / Tháng / Năm trích xuất từ startTime
    var day: Int { Calendar.current.component(.day, from: startTime) }
    var month: Int { Calendar.current.component(.month, from: startTime) }
    var year: Int { Calendar.current.component(.year, from: startTime) }

    var displayTitle: String {
        let trimmed = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if !phoneNumber.isEmpty { return phoneNumber }
        if !zaloName.isEmpty { return "Zalo: \(zaloName)" }
        if !facebookName.isEmpty { return "FB: \(facebookName)" }
        return "Cuộc gọi chưa đặt tên"
    }

    var formattedDuration: String {
        let total = max(0, Int(duration))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

// MARK: - Danh bạ liên hệ

struct ContactItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var fullName: String
    var phoneNumbers: [String]
    var zaloName: String
    var facebookName: String
    var notes: String
    var avatarImageFileName: String?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var primaryPhone: String {
        phoneNumbers.first ?? ""
    }

    var initials: String {
        let parts = fullName.split(separator: " ")
        if parts.count >= 2, let first = parts.first?.first, let last = parts.last?.first {
            return "\(first)\(last)".uppercased()
        }
        return String(fullName.prefix(2)).uppercased()
    }
}

// MARK: - Bộ lọc tìm kiếm nâng cao

enum DurationFilterOption: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case under1Min = "Dưới 1 phút"
    case oneToFiveMin = "1 - 5 phút"
    case over5Min = "Trên 5 phút"

    var id: String { rawValue }
}

struct SearchFilter: Equatable {
    var query: String = ""
    var useDateRange: Bool = false
    var dateFrom: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var dateTo: Date = Date()
    var specificDay: Int? = nil
    var specificMonth: Int? = nil
    var specificYear: Int? = nil
    var useStartHourFilter: Bool = false
    var startHourFrom: Int = 0
    var startHourTo: Int = 23
    var durationOption: DurationFilterOption = .all
    var selectedSources: Set<CallSource> = []
    var contactNameFilter: String = ""
    var phoneFilter: String = ""
    var onlyWithNotes: Bool = false
    var onlyFavorites: Bool = false
    var onlyWithTranscript: Bool = false

    var isDefault: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !useDateRange &&
        specificDay == nil &&
        specificMonth == nil &&
        specificYear == nil &&
        !useStartHourFilter &&
        durationOption == .all &&
        selectedSources.isEmpty &&
        contactNameFilter.isEmpty &&
        phoneFilter.isEmpty &&
        !onlyWithNotes &&
        !onlyFavorites &&
        !onlyWithTranscript
    }

    var activeFilterCount: Int {
        var count = 0
        if useDateRange { count += 1 }
        if specificDay != nil || specificMonth != nil || specificYear != nil { count += 1 }
        if useStartHourFilter { count += 1 }
        if durationOption != .all { count += 1 }
        if !selectedSources.isEmpty { count += 1 }
        if !contactNameFilter.isEmpty { count += 1 }
        if !phoneFilter.isEmpty { count += 1 }
        if onlyWithNotes { count += 1 }
        if onlyFavorites { count += 1 }
        if onlyWithTranscript { count += 1 }
        return count
    }
}

// MARK: - Cài đặt ứng dụng

struct AppSettings: Codable, Equatable {
    var recordingQuality: RecordingQuality = .high
    var audioFormat: AudioFormatOption = .m4a
    var appearanceMode: AppAppearanceMode = .system
    var enableFaceID: Bool = false
    var autoLockOnBackground: Bool = true
    var encryptSensitiveFiles: Bool = false
    var hidePreviewContent: Bool = false
    var autoDeleteTrashDays: Int = 30
    var enableICloudDriveSync: Bool = false
    var allowCloudSpeechFallback: Bool = false
    var preferredStorageFolderName: String = "Recordings"
    var appLanguage: String = "Tiếng Việt"
    var enableBackgroundCallMonitor: Bool = false
    var autoRecordOnCall: Bool = true
    var notifyOnCallDetected: Bool = true
}
