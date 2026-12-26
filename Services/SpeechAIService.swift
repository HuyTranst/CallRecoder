import Foundation
import Speech
import NaturalLanguage

/// Dịch vụ AI trên thiết bị: Speech-to-Text Tiếng Việt, Tóm tắt, Chủ đề, Đánh dấu đoạn quan trọng & Tạo ghi chú
@MainActor
final class SpeechAIService: ObservableObject {
    static let shared = SpeechAIService()

    @Published var isProcessing: Bool = false
    @Published var statusMessage: String = ""

    private init() {}

    func requestSpeechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    struct AIAnalysisResult {
        let transcript: String
        let summary: String
        let topics: [String]
        let suggestedBookmarks: [AudioBookmark]
        let generatedNote: String
    }

    /// Chuyển giọng nói thành văn bản (tiếng Việt) và phân tích nội dung trên thiết bị
    func transcribeAndAnalyze(record: CallRecord, dataStore: DataStore) async throws -> AIAnalysisResult {
        isProcessing = true
        statusMessage = "Đang kiểm tra quyền nhận dạng giọng nói..."
        defer {
            isProcessing = false
            statusMessage = ""
        }

        let authStatus = await requestSpeechPermission()
        guard authStatus == .authorized else {
            throw NSError(
                domain: "SpeechAIService",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Chưa được cấp quyền Nhận dạng giọng nói (Speech Recognition) trong Cài đặt iPhone."]
            )
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN")), recognizer.isAvailable else {
            throw NSError(
                domain: "SpeechAIService",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Bộ nhận dạng tiếng Việt (vi-VN) hiện không khả dụng trên thiết bị."]
            )
        }

        // Ưu tiên xử lý trên thiết bị để bảo vệ quyền riêng tư
        let useOnDevice = recognizer.supportsOnDeviceRecognition
        if !useOnDevice && !dataStore.settings.allowCloudSpeechFallback {
            throw NSError(
                domain: "SpeechAIService",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Thiết bị chưa hỗ trợ nhận dạng tiếng Việt ngoại tuyến (On-Device). Bạn có thể bật 'Cho phép nhận dạng đám mây khi cần' trong Cài đặt nếu đồng ý."]
            )
        }

        let sourceURL = dataStore.audioURL(for: record)
        var tempDecrypted: URL? = nil
        let audioURL: URL
        if record.isEncrypted {
            let dec = try SecurityService.shared.decryptFileToTemporaryURL(at: sourceURL, fileExtension: record.audioFormat)
            tempDecrypted = dec
            audioURL = dec
        } else {
            audioURL = sourceURL
        }
        defer {
            if let tempDecrypted { try? FileManager.default.removeItem(at: tempDecrypted) }
        }

        statusMessage = useOnDevice
            ? "Đang chuyển giọng nói thành văn bản (On-Device)..."
            : "Đang chuyển giọng nói thành văn bản..."

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.requiresOnDeviceRecognition = useOnDevice
        request.shouldReportPartialResults = false
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }

        let recognitionResult: SFSpeechRecognitionResult = try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                if let error, !didResume {
                    didResume = true
                    continuation.resume(throwing: error)
                    return
                }
                if let result, result.isFinal, !didResume {
                    didResume = true
                    continuation.resume(returning: result)
                }
            }
        }

        let transcriptText = recognitionResult.bestTranscription.formattedString
        let segments = recognitionResult.bestTranscription.segments

        statusMessage = "Đang phân tích tóm tắt và chủ đề..."
        let nlp = Self.analyzeText(transcriptText, segments: segments)

        return AIAnalysisResult(
            transcript: transcriptText,
            summary: nlp.summary,
            topics: nlp.topics,
            suggestedBookmarks: nlp.bookmarks,
            generatedNote: nlp.generatedNote
        )
    }

    /// Phân tích văn bản hoàn toàn ngoại tuyến bằng NaturalLanguage + Heuristics tiếng Việt
    nonisolated static func analyzeText(
        _ text: String,
        segments: [SFTranscriptionSegment] = []
    ) -> (summary: String, topics: [String], bookmarks: [AudioBookmark], generatedNote: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ("", [], [], "")
        }

        // 1. Tách câu bằng NLTokenizer
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = trimmed
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { range, _ in
            let s = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { sentences.append(s) }
            return true
        }
        if sentences.isEmpty { sentences = [trimmed] }

        // 2. Từ khóa hành động & thông tin quan trọng tiếng Việt
        let actionKeywords = [
            "dat hang", "dat camera", "bao gia", "chuyen khoan", "thanh toan", "dia chi",
            "hen", "lich hen", "ngay mai", "hom nay", "hom qua", "giao hang", "lap dat",
            "hop dong", "hoa don", "xac nhan", "chot", "luu y", "quan trong", "cam ket",
            "bao hanh", "su co", "khac phuc", "so dien thoai", "zalo", "gmail", "email"
        ]

        let scoredSentences: [(index: Int, sentence: String, score: Int)] = sentences.enumerated().map { idx, sentence in
            let norm = VietnameseTextNormalizer.normalize(sentence)
            var score = 0
            for kw in actionKeywords where norm.contains(kw) {
                score += 3
            }
            // Câu chứa con số (giá tiền, SĐT, ngày giờ) thường mang thông tin quan trọng
            if sentence.rangeOfCharacter(from: .decimalDigits) != nil {
                score += 2
            }
            if sentence.count > 25 && sentence.count < 220 {
                score += 1
            }
            return (idx, sentence, score)
        }

        let topSentences = scoredSentences
            .sorted { $0.score > $1.score }
            .prefix(3)
            .sorted { $0.index < $1.index }
            .map { $0.sentence }

        let summary = topSentences.joined(separator: " ")

        // 3. Tự động nhận diện chủ đề
        let normAll = VietnameseTextNormalizer.normalize(trimmed)
        let topicRules: [(topic: String, keywords: [String])] = [
            ("Đơn hàng & Camera", ["dat hang", "dat camera", "camera", "imou", "dahua", "lap dat", "giao hang"]),
            ("Báo giá & Tài chính", ["bao gia", "gia", "tien", "chuyen khoan", "thanh toan", "hoa don", "tai khoan"]),
            ("Lịch hẹn & Công việc", ["hen", "lich", "hop", "du an", "cong viec", "deadline", "ngay mai"]),
            ("Hỗ trợ kỹ thuật", ["loi", "khac phuc", "bao hanh", "cau hinh", "mang", "wifi", "mat khau"]),
            ("Thông tin liên hệ", ["dia chi", "so dien thoai", "zalo", "facebook", "email"])
        ]

        var detectedTopics: [String] = []
        for rule in topicRules {
            if rule.keywords.contains(where: { normAll.contains($0) }) {
                detectedTopics.append(rule.topic)
            }
        }
        if detectedTopics.isEmpty {
            detectedTopics.append("Trao đổi chung")
        }

        // 4. Đánh dấu đoạn quan trọng theo timestamp từ segments (nếu có)
        var bookmarks: [AudioBookmark] = []
        if !segments.isEmpty {
            var lastBookmarkTime: TimeInterval = -15
            for segment in segments {
                let normWord = VietnameseTextNormalizer.normalize(segment.substring)
                let isImportantWord = ["camera", "gia", "chuyen", "hen", "dia", "chot", "dat", "bao", "luu"].contains(normWord)
                if isImportantWord && (segment.timestamp - lastBookmarkTime >= 10) {
                    lastBookmarkTime = segment.timestamp
                    bookmarks.append(
                        AudioBookmark(
                            timestamp: segment.timestamp,
                            title: "Điểm nhấn: \(segment.substring)",
                            note: "Tự động phát hiện bởi AI trên thiết bị",
                            isAutoAI: true
                        )
                    )
                    if bookmarks.count >= 5 { break }
                }
            }
        }

        // 5. Tạo ghi chú gợi ý
        let topicLine = "Chủ đề: \(detectedTopics.joined(separator: ", "))"
        let generatedNote = "\(topicLine)\nTóm tắt: \(summary)"

        return (summary, detectedTopics, bookmarks, generatedNote)
    }
}
