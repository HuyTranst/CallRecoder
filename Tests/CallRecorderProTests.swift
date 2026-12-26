import XCTest
@testable import CallRecorderPro

final class CallRecorderProTests: XCTestCase {

    func testVietnameseDiacriticInsensitiveSearch() {
        let samples = ["Nguyễn Văn A", "NGUYỄN VĂN A", "nguyễn văn a", "Nguyen Van A"]
        for sample in samples {
            XCTAssertTrue(
                VietnameseTextNormalizer.fuzzyContains(haystack: sample, query: "nguyen van a"),
                "Phải tìm thấy '\(sample)' khi tìm 'nguyen van a'"
            )
        }
        XCTAssertEqual(VietnameseTextNormalizer.normalize("Đặng Hoàng Phúc"), "dang hoang phuc")
    }

    func testPhoneNormalizationAndSearch() {
        XCTAssertEqual(VietnameseTextNormalizer.normalizePhone("0901 234.567-8"), "09012345678")
        XCTAssertEqual(VietnameseTextNormalizer.normalizePhone("+84 912-345.678"), "0912345678")

        let record = CallRecord(
            contactName: "Nguyễn Văn A",
            phoneNumber: "0901.234-567",
            zaloName: "VanA_Zalo",
            facebookName: "VanA.FB",
            callSource: .zalo,
            captureMethod: .speakerphoneMic,
            startTime: Date(),
            endTime: Date().addingTimeInterval(95),
            duration: 95,
            notes: "Khách đặt camera Imou ngày hôm qua",
            tags: ["Khách hàng"],
            audioFileName: "2026-12-26_10-30_NguyenVanA_Zalo.m4a",
            fileSizeBytes: 245000,
            audioFormat: "m4a",
            sampleRate: 44100,
            bitRate: 128000
        )

        var filter = SearchFilter()
        filter.query = "0901 234 567"
        let matched = VietnameseTextNormalizer.searchRecords([record], filter: filter)
        XCTAssertEqual(matched.count, 1)

        filter.query = "khach dat camera"
        XCTAssertEqual(VietnameseTextNormalizer.searchRecords([record], filter: filter).count, 1)
    }

    func testRecordingFileNameConvention() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 26
        comps.hour = 9
        comps.minute = 5
        comps.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        let date = Calendar(identifier: .gregorian).date(from: comps)!

        let name = VietnameseTextNormalizer.buildRecordingFileName(
            date: date,
            contactName: "Trần Thị Bình",
            source: .zalo,
            fileExtension: "m4a"
        )
        XCTAssertTrue(name.hasPrefix("2026-12-26_"))
        XCTAssertTrue(name.hasSuffix("_TranThiBinh_Zalo.m4a"))
    }

    func testAdvancedCombinedFilters() {
        let now = Date()
        let r1 = CallRecord(
            contactName: "Lê Minh",
            phoneNumber: "0988111222",
            zaloName: "",
            facebookName: "",
            callSource: .sim,
            captureMethod: .speakerphoneMic,
            startTime: now,
            endTime: now.addingTimeInterval(180),
            duration: 180,
            notes: "Đã chốt đơn",
            tags: [],
            audioFileName: "a.m4a",
            fileSizeBytes: 1000,
            audioFormat: "m4a",
            sampleRate: 44100,
            bitRate: 128000,
            isFavorite: true
        )
        let r2 = CallRecord(
            contactName: "Phạm Hùng",
            phoneNumber: "0977333444",
            zaloName: "",
            facebookName: "",
            callSource: .messenger,
            captureMethod: .speakerphoneMic,
            startTime: now,
            endTime: now.addingTimeInterval(30),
            duration: 30,
            notes: "",
            tags: [],
            audioFileName: "b.m4a",
            fileSizeBytes: 1000,
            audioFormat: "m4a",
            sampleRate: 44100,
            bitRate: 128000,
            isFavorite: false
        )

        var filter = SearchFilter()
        filter.selectedSources = [.sim]
        filter.durationOption = .oneToFiveMin
        filter.onlyFavorites = true
        filter.onlyWithNotes = true

        let res = VietnameseTextNormalizer.searchRecords([r1, r2], filter: filter)
        XCTAssertEqual(res.map(\.id), [r1.id])
    }

    func testAESGCMEncryptionRoundTrip() throws {
        let sample = Data("Du lieu am thanh bi mat 2026".utf8)
        let encrypted = try SecurityService.shared.encryptData(sample)
        XCTAssertNotEqual(encrypted, sample)
        let decrypted = try SecurityService.shared.decryptData(encrypted)
        XCTAssertEqual(decrypted, sample)
    }

    func testOnDeviceNLPSummarizer() {
        let text = "Chào anh, em đặt 2 camera Imou ngoài trời lắp đặt ngày mai tại địa chỉ 123 Lê Lợi. Tổng chi phí 2 triệu 500 nghìn, anh gửi số tài khoản để em chuyển khoản nhé."
        let result = SpeechAIService.analyzeText(text)
        XCTAssertFalse(result.summary.isEmpty)
        XCTAssertTrue(result.topics.contains("Đơn hàng & Camera"))
        XCTAssertTrue(result.generatedNote.contains("Chủ đề:"))
    }

    func testBackgroundCallMonitorSettingsDefaults() {
        var settings = AppSettings()
        XCTAssertFalse(settings.enableBackgroundCallMonitor)
        XCTAssertTrue(settings.autoRecordOnCall)
        XCTAssertTrue(settings.notifyOnCallDetected)
        settings.enableBackgroundCallMonitor = true
        XCTAssertTrue(settings.enableBackgroundCallMonitor)
    }
}
