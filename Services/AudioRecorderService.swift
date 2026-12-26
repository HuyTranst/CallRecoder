import Foundation
import AVFoundation
import Combine

/// Dịch vụ ghi âm hợp lệ trên iOS qua AVFoundation & nhập file âm thanh
@MainActor
final class AudioRecorderService: NSObject, ObservableObject {
    static let shared = AudioRecorderService()

    @Published var status: RecordingStatus = .idle
    @Published var elapsedTime: TimeInterval = 0
    @Published var liveLevels: [Float] = Array(repeating: 0.08, count: 48)
    @Published var currentFileName: String = ""

    private var audioRecorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var startDate: Date?
    private var activeDraftRecord: CallRecord?
    private var activeTempURL: URL?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    // MARK: - Quyền Micro

    func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Bắt đầu ghi âm

    func startRecording(
        source: CallSource,
        captureMethod: CaptureMethod,
        contact: ContactItem?,
        contactName: String,
        phoneNumber: String,
        zaloName: String,
        facebookName: String,
        notes: String,
        tags: [String],
        dataStore: DataStore,
        bypassConsentPromptForAutomation: Bool = false
    ) async {
        // Kiểm tra nguồn âm thanh hợp lệ
        if captureMethod == .internalAttempt && !source.supportsInternalSystemCapture {
            status = .unsupportedSource(
                "Không hỗ trợ thu âm nội bộ \(source.displayName) do giới hạn bảo mật & Sandbox của iOS. Hãy chọn 'Micro + Loa ngoài' (với sự đồng ý của các bên) hoặc 'Nhập file'."
            )
            return
        }

        // Kiểm tra dung lượng trống trước khi ghi (tối thiểu 50 MB)
        if dataStore.availableDiskSpaceBytes > 0 && dataStore.availableDiskSpaceBytes < 50 * 1024 * 1024 {
            status = .error("Thiết bị không đủ dung lượng trống (dưới 50 MB). Vui lòng giải phóng bộ nhớ trước khi ghi âm.")
            return
        }

        let granted = await requestMicrophonePermission()
        guard granted else {
            status = .error("Ứng dụng chưa được cấp quyền Micro. Vui lòng bật quyền Micro trong Cài đặt iPhone.")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.allowBluetooth, .allowBluetoothA2DP]
            if captureMethod == .speakerphoneMic {
                options.insert(.defaultToSpeaker)
                options.insert(.mixWithOthers)
            }
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            try session.setActive(true)

            let now = Date()
            let resolvedName = contactName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (contact?.fullName ?? "")
                : contactName

            let formatExt = dataStore.settings.audioFormat.fileExtension
            let fileName = dataStore.uniqueAudioFileName(
                date: now,
                contactName: resolvedName,
                source: source,
                fileExtension: formatExt
            )
            let fileURL = dataStore.recordingsDirectory.appendingPathComponent(fileName)

            let recorderSettings = buildRecorderSettings(
                quality: dataStore.settings.recordingQuality,
                format: dataStore.settings.audioFormat
            )

            let recorder = try AVAudioRecorder(url: fileURL, settings: recorderSettings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true

            guard recorder.record() else {
                status = .error("Không thể khởi động bộ ghi âm AVAudioRecorder.")
                return
            }

            audioRecorder = recorder
            startDate = now
            elapsedTime = 0
            currentFileName = fileName
            liveLevels = Array(repeating: 0.08, count: 48)

            let draft = CallRecord(
                contactId: contact?.id,
                contactName: resolvedName,
                phoneNumber: phoneNumber.isEmpty ? (contact?.primaryPhone ?? "") : phoneNumber,
                zaloName: zaloName.isEmpty ? (contact?.zaloName ?? "") : zaloName,
                facebookName: facebookName.isEmpty ? (contact?.facebookName ?? "") : facebookName,
                callSource: source,
                captureMethod: captureMethod,
                startTime: now,
                endTime: now,
                duration: 0,
                notes: notes,
                tags: tags,
                audioFileName: fileName,
                fileSizeBytes: 0,
                audioFormat: formatExt,
                sampleRate: Int(dataStore.settings.recordingQuality.sampleRate),
                bitRate: dataStore.settings.recordingQuality.bitRate,
                isEncrypted: false
            )
            activeDraftRecord = draft
            activeTempURL = fileURL
            dataStore.savePendingRecordingCheckpoint(draft)

            status = .recording
            startMeterTimer(dataStore: dataStore)
        } catch {
            status = .error("Lỗi cấu hình âm thanh: \(error.localizedDescription)")
        }
    }

    func pauseRecording() {
        guard status == .recording, let recorder = audioRecorder else { return }
        recorder.pause()
        status = .paused
        meterTimer?.invalidate()
        meterTimer = nil
    }

    func resumeRecording(dataStore: DataStore) {
        guard status == .paused, let recorder = audioRecorder else { return }
        if recorder.record() {
            status = .recording
            startMeterTimer(dataStore: dataStore)
        }
    }

    @discardableResult
    func stopAndSave(dataStore: DataStore) -> CallRecord? {
        meterTimer?.invalidate()
        meterTimer = nil

        guard let recorder = audioRecorder, var draft = activeDraftRecord, let fileURL = activeTempURL else {
            status = .idle
            return nil
        }

        let finalDuration = max(elapsedTime, recorder.currentTime)
        recorder.stop()
        audioRecorder = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        draft.endTime = Date()
        draft.duration = finalDuration

        // Mã hóa file nếu người dùng bật bảo mật AES-GCM
        if dataStore.settings.encryptSensitiveFiles {
            do {
                try SecurityService.shared.encryptFile(at: fileURL)
                draft.isEncrypted = true
            } catch {
                draft.isEncrypted = false
            }
        }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let size = attrs[.size] as? Int64 {
            draft.fileSizeBytes = size
        }

        dataStore.clearPendingRecordingCheckpoint()
        dataStore.addRecord(draft)

        activeDraftRecord = nil
        activeTempURL = nil
        elapsedTime = 0
        status = .completed
        return draft
    }

    func resetToIdle() {
        if !status.isActive {
            status = .idle
            currentFileName = ""
            liveLevels = Array(repeating: 0.08, count: 48)
        }
    }

    // MARK: - Nhập file ghi âm từ ứng dụng khác (Files, Voice Memos, AirDrop)

    func importAudioFile(
        from externalURL: URL,
        source: CallSource = .imported,
        contact: ContactItem? = nil,
        contactName: String = "",
        phoneNumber: String = "",
        notes: String = "",
        dataStore: DataStore
    ) async throws -> CallRecord {
        let accessed = externalURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { externalURL.stopAccessingSecurityScopedResource() }
        }

        let ext = externalURL.pathExtension.isEmpty ? "m4a" : externalURL.pathExtension.lowercased()
        let fallbackName = contactName.isEmpty
            ? (contact?.fullName ?? (externalURL.deletingPathExtension().lastPathComponent))
            : contactName

        let now = Date()
        let destFileName = dataStore.uniqueAudioFileName(
            date: now,
            contactName: fallbackName,
            source: source,
            fileExtension: ext
        )
        let destURL = dataStore.recordingsDirectory.appendingPathComponent(destFileName)

        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: externalURL, to: destURL)

        let asset = AVURLAsset(url: destURL)
        let cmDuration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(cmDuration).isFinite ? max(0, CMTimeGetSeconds(cmDuration)) : 0

        var isEncrypted = false
        if dataStore.settings.encryptSensitiveFiles {
            try? SecurityService.shared.encryptFile(at: destURL)
            isEncrypted = true
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
        let size = (attrs?[.size] as? Int64) ?? 0

        let record = CallRecord(
            contactId: contact?.id,
            contactName: fallbackName,
            phoneNumber: phoneNumber.isEmpty ? (contact?.primaryPhone ?? "") : phoneNumber,
            zaloName: contact?.zaloName ?? "",
            facebookName: contact?.facebookName ?? "",
            callSource: source,
            captureMethod: .importedFile,
            startTime: now,
            endTime: now.addingTimeInterval(durationSeconds),
            duration: durationSeconds,
            notes: notes.isEmpty ? "Nhập từ tệp: \(externalURL.lastPathComponent)" : notes,
            tags: ["Nhập ngoài"],
            audioFileName: destFileName,
            fileSizeBytes: size,
            audioFormat: ext,
            sampleRate: 44100,
            bitRate: 128000,
            isEncrypted: isEncrypted
        )

        dataStore.addRecord(record)
        return record
    }

    // MARK: - Helpers

    private func startMeterTimer(dataStore: DataStore) {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let recorder = self.audioRecorder else { return }
                recorder.updateMeters()
                self.elapsedTime = recorder.currentTime
                let power = recorder.averagePower(forChannel: 0)
                let normalized = max(0.06, min(1.0, (power + 55.0) / 55.0))
                self.liveLevels.removeFirst()
                self.liveLevels.append(normalized)

                if Int(self.elapsedTime) % 5 == 0, var draft = self.activeDraftRecord {
                    draft.duration = self.elapsedTime
                    dataStore.savePendingRecordingCheckpoint(draft)
                }
            }
        }
    }

    private func buildRecorderSettings(quality: RecordingQuality, format: AudioFormatOption) -> [String: Any] {
        switch format {
        case .m4a:
            return [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: quality.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                AVEncoderBitRateKey: quality.bitRate
            ]
        case .wav:
            return [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: quality.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .caf:
            return [
                AVFormatIDKey: Int(kAudioFormatAppleLossless),
                AVSampleRateKey: quality.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }

        Task { @MainActor in
            if type == .began && self.status == .recording {
                self.pauseRecording()
            }
        }
    }
}

extension AudioRecorderService: AVAudioRecorderDelegate {
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in
            self.status = .error(error?.localizedDescription ?? "Lỗi mã hóa âm thanh.")
        }
    }
}
