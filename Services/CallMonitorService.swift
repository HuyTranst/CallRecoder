import Foundation
import CallKit
import AVFoundation
import UserNotifications
import Combine

/// Dịch vụ chạy ngầm lắng nghe cuộc gọi qua CallKit (CXCallObserver) và tự động kích hoạt ghi âm
@MainActor
final class CallMonitorService: NSObject, ObservableObject {
    static let shared = CallMonitorService()

    enum MonitorState: Equatable {
        case inactive
        case monitoringBackground
        case incomingCallDetected
        case callConnectedAutoRecording
        case interruptedBySystem(String)

        var title: String {
            switch self {
            case .inactive: return "Chưa bật chạy ngầm"
            case .monitoringBackground: return "Đang chạy ngầm chờ cuộc gọi"
            case .incomingCallDetected: return "Phát hiện cuộc gọi đến..."
            case .callConnectedAutoRecording: return "Cuộc gọi đang kết nối — Tự động ghi âm"
            case .interruptedBySystem: return "iOS tạm ngắt Micro trong cuộc gọi"
            }
        }
    }

    @Published var state: MonitorState = .inactive
    @Published var lastEventMessage: String = ""
    @Published var activeCallUUID: UUID?

    private let callObserver = CXCallObserver()
    private var keepAlivePlayer: AVAudioPlayer?
    private var isMonitoringEnabled = false
    private var autoRecordEnabled = true
    private var notifyEnabled = true
    private var callStartDate: Date?
    private var callDirectionLabel: String = "Cuộc gọi"
    private var lastAutoRecordFailureReason: String = ""

    private override init() {
        super.init()
        callObserver.setDelegate(self, queue: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    // MARK: - Đồng bộ với Cài đặt

    func syncWithSettings(_ settings: AppSettings) {
        autoRecordEnabled = settings.autoRecordOnCall
        notifyEnabled = settings.notifyOnCallDetected

        if settings.enableBackgroundCallMonitor {
            if !isMonitoringEnabled {
                startBackgroundMonitoring()
            }
        } else {
            stopBackgroundMonitoring()
        }
    }

    func startBackgroundMonitoring() {
        isMonitoringEnabled = true
        requestNotificationPermissionIfNeeded()
        startSilentKeepAliveIfNeeded()
        if state == .inactive {
            state = .monitoringBackground
            lastEventMessage = "Ứng dụng đang chạy ngầm để theo dõi cuộc gọi qua CallKit."
        }
    }

    func stopBackgroundMonitoring() {
        isMonitoringEnabled = false
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        activeCallUUID = nil
        state = .inactive
        lastEventMessage = ""
    }

    // MARK: - Giữ tiến trình chạy ngầm hợp lệ bằng Audio Session nền (Silent Keep-Alive)

    private func startSilentKeepAliveIfNeeded() {
        guard isMonitoringEnabled else { return }
        guard !AudioRecorderService.shared.status.isActive else { return }
        if keepAlivePlayer?.isPlaying == true { return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.mixWithOthers, .allowBluetooth, .defaultToSpeaker]
            )
            try session.setActive(true)

            let silentURL = try createSilentWavFileIfNeeded()
            let player = try AVAudioPlayer(contentsOf: silentURL)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()
            keepAlivePlayer = player
        } catch {
            lastEventMessage = "Không thể giữ Audio Session chạy ngầm: \(error.localizedDescription)"
        }
    }

    private func pauseSilentKeepAliveForRecording() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
    }

    /// Tạo tệp WAV im lặng 1 giây (8kHz mono 16-bit) trong thư mục tạm
    private func createSilentWavFileIfNeeded() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("crp_silent_keepalive.wav")
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }

        let sampleRate: UInt32 = 8000
        let numSamples: UInt32 = 8000
        let dataSize: UInt32 = numSamples * 2
        let fileSize: UInt32 = 36 + dataSize

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(contentsOf: withUnsafeBytes(of: fileSize.littleEndian) { Array($0) })
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // PCM
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) }) // Mono
        data.append(contentsOf: withUnsafeBytes(of: sampleRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: (sampleRate * 2).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt16(2).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: UInt16(16).littleEndian) { Array($0) })
        data.append(contentsOf: "data".utf8)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        data.append(Data(count: Int(dataSize)))

        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Xử lý sự kiện CallKit

    private func handleCallStateChange(_ call: CXCall) {
        guard isMonitoringEnabled else { return }

        if call.hasEnded {
            if activeCallUUID == call.uuid || AudioRecorderService.shared.status.isActive {
                activeCallUUID = nil
                if AudioRecorderService.shared.status.isActive {
                    let saved = AudioRecorderService.shared.stopAndSave(dataStore: DataStore.shared)
                    if let saved {
                        lastEventMessage = "Cuộc gọi kết thúc — Đã tự động lưu: \(saved.audioFileName)"
                        sendLocalNotification(
                            title: "Đã lưu bản ghi cuộc gọi",
                            body: "Tệp \(saved.audioFileName) đã được lưu vào Thư viện."
                        )
                    }
                } else {
                    let end = Date()
                    let start = callStartDate ?? end
                    let duration = max(0, end.timeIntervalSince(start))
                    let reason = lastAutoRecordFailureReason.isEmpty
                        ? "iOS chiếm quyền phần cứng âm thanh khi gọi SIM/VoIP."
                        : lastAutoRecordFailureReason

                    let logRecord = CallRecord(
                        contactName: "\(callDirectionLabel) (Chưa có audio)",
                        phoneNumber: "",
                        zaloName: "",
                        facebookName: "",
                        callSource: .sim,
                        captureMethod: .speakerphoneMic,
                        startTime: start,
                        endTime: end,
                        duration: duration,
                        notes: "Phát hiện \(callDirectionLabel.lowercased()) tự động nhưng iOS đã chặn Micro trong lúc gọi: \(reason) Hãy nhấn 'Gắn file âm thanh' để nhập bản ghi từ Files/iOS.",
                        tags: ["Nhật ký cuộc gọi", "iOS chặn Mic"],
                        audioFileName: "",
                        fileSizeBytes: 0,
                        audioFormat: "m4a",
                        sampleRate: 44100,
                        bitRate: 128000
                    )
                    DataStore.shared.addRecord(logRecord)

                    lastEventMessage = "Cuộc gọi kết thúc. Đã lưu nhật ký cuộc gọi vì iOS chặn Micro: \(reason)"
                    sendLocalNotification(
                        title: "Đã lưu nhật ký cuộc gọi",
                        body: "iOS chặn Micro khi đang gọi. Mở app để gắn file âm thanh từ Files/iOS nếu có."
                    )
                }
                callStartDate = nil
                lastAutoRecordFailureReason = ""
                state = .monitoringBackground
                startSilentKeepAliveIfNeeded()
            }
            return
        }

        // Cuộc gọi đang đổ chuông (chưa kết nối)
        if !call.hasConnected {
            activeCallUUID = call.uuid
            callStartDate = Date()
            callDirectionLabel = call.isOutgoing ? "Cuộc gọi đi" : "Cuộc gọi đến"
            lastAutoRecordFailureReason = ""
            state = .incomingCallDetected
            lastEventMessage = "Phát hiện \(callDirectionLabel.lowercased()). Sẵn sàng kích hoạt ghi âm khi kết nối."
            if notifyEnabled {
                sendLocalNotification(
                    title: "\(callDirectionLabel) được phát hiện",
                    body: autoRecordEnabled
                        ? "Ứng dụng sẽ tự động thử ghi âm qua Micro/Loa ngoài khi cuộc gọi kết nối."
                        : "Mở Call Recorder Pro để bắt đầu ghi âm."
                )
            }
            return
        }

        // Cuộc gọi đã kết nối
        if call.hasConnected && !call.hasEnded {
            activeCallUUID = call.uuid
            if callStartDate == nil {
                callStartDate = Date()
                callDirectionLabel = call.isOutgoing ? "Cuộc gọi đi" : "Cuộc gọi đến"
            }
            if autoRecordEnabled && !AudioRecorderService.shared.status.isActive {
                Task {
                    await triggerAutoRecordingForConnectedCall()
                }
            }
        }
    }

    private func triggerAutoRecordingForConnectedCall() async {
        pauseSilentKeepAliveForRecording()
        await AudioRecorderService.shared.startRecording(
            source: .sim,
            captureMethod: .speakerphoneMic,
            contact: nil,
            contactName: "CuocGoiTuDong",
            phoneNumber: "",
            zaloName: "",
            facebookName: "",
            notes: "Tự động kích hoạt khi phát hiện cuộc gọi kết nối (CallKit).",
            tags: ["Tự động", "Cuộc gọi"],
            dataStore: DataStore.shared,
            bypassConsentPromptForAutomation: true
        )

        if AudioRecorderService.shared.status == .recording {
            state = .callConnectedAutoRecording
            lastEventMessage = "Đang tự động ghi âm cuộc gọi qua Micro/Loa ngoài."
            if notifyEnabled {
                sendLocalNotification(
                    title: "Đang tự động ghi âm",
                    body: "Bật loa ngoài để thu âm rõ hai chiều. Bản ghi sẽ tự lưu khi cúp máy."
                )
            }
        } else if case .error(let err) = AudioRecorderService.shared.status {
            lastAutoRecordFailureReason = err
            state = .interruptedBySystem(err)
            lastEventMessage = "iOS tạm chặn Micro trong lúc gọi SIM/VoIP (\(err))."
            if notifyEnabled {
                sendLocalNotification(
                    title: "iOS tạm khóa Micro khi đang gọi",
                    body: "iOS giới hạn thu âm nội bộ cuộc gọi. Sau khi cúp máy bạn có thể nhập file từ Ghi chú/Files."
                )
            }
        }
    }

    // MARK: - Xử lý gián đoạn âm thanh từ iOS

    @objc private func handleInterruption(_ notification: Notification) {
        guard isMonitoringEnabled,
              let info = notification.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }

        Task { @MainActor in
            switch type {
            case .began:
                if self.activeCallUUID != nil {
                    self.state = .interruptedBySystem("Hệ thống iOS đang chiếm quyền âm thanh cho cuộc gọi.")
                    self.lastEventMessage = "iOS đã tạm ngắt luồng Micro khi cuộc gọi chiếm quyền âm thanh."
                }
            case .ended:
                if self.activeCallUUID != nil && self.autoRecordEnabled {
                    if AudioRecorderService.shared.status == .paused {
                        AudioRecorderService.shared.resumeRecording(dataStore: DataStore.shared)
                        self.state = .callConnectedAutoRecording
                    } else if !AudioRecorderService.shared.status.isActive {
                        await self.triggerAutoRecordingForConnectedCall()
                    }
                } else {
                    self.startSilentKeepAliveIfNeeded()
                    if self.isMonitoringEnabled {
                        self.state = .monitoringBackground
                    }
                }
            @unknown default:
                break
            }
        }
    }

    // MARK: - Thông báo cục bộ

    func requestNotificationPermissionIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func sendLocalNotification(title: String, body: String) {
        guard notifyEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "crp_call_\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

extension CallMonitorService: CXCallObserverDelegate {
    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        Task { @MainActor in
            self.handleCallStateChange(call)
        }
    }
}
