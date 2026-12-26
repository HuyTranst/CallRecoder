import SwiftUI
import UniformTypeIdentifiers

struct RecorderView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var callMonitor = CallMonitorService.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedSource: CallSource = .microphone
    @State private var selectedCaptureMethod: CaptureMethod = .microphone
    @State private var selectedContact: ContactItem?
    @State private var contactName: String = ""
    @State private var phoneNumber: String = ""
    @State private var zaloName: String = ""
    @State private var facebookName: String = ""
    @State private var notes: String = ""
    @State private var tagsText: String = ""
    @State private var hasParticipantConsent: Bool = false

    @State private var showImportPicker = false
    @State private var showCapabilitySheet = false
    @State private var lastSavedRecord: CallRecord?
    @State private var alertMessage: String?
    @State private var showAlert = false

    var onOpenRecord: (CallRecord) -> Void

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusBannerCard
                    backgroundCallMonitorCard
                    liveRecorderCard
                    sourceAndMethodCard
                    metadataFormCard
                }
                .padding()
            }
            .background(AppTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Ghi âm cuộc gọi")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showCapabilitySheet = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                }
            }
            .sheet(isPresented: $showCapabilitySheet) {
                iOSCapabilitySheet
            }
            .sheet(isPresented: $showImportPicker) {
                DocumentPickerView(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav]) { url in
                    Task {
                        do {
                            let imported = try await recorder.importAudioFile(
                                from: url,
                                source: selectedSource == .microphone ? .imported : selectedSource,
                                contact: selectedContact,
                                contactName: contactName,
                                phoneNumber: phoneNumber,
                                notes: notes,
                                dataStore: dataStore
                            )
                            lastSavedRecord = imported
                            alertMessage = "Đã nhập bản ghi: \(imported.audioFileName)"
                        } catch {
                            alertMessage = "Lỗi nhập file: \(error.localizedDescription)"
                        }
                        showAlert = true
                    }
                }
            }
            .alert("Thông báo", isPresented: $showAlert) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Chế độ chạy ngầm & Tự động ghi âm khi có cuộc gọi

    private var backgroundCallMonitorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Chạy ngầm & Tự động ghi âm", systemImage: "phone.arrow.down.left.fill")
                    .font(.headline)
                    .foregroundColor(AppTheme.primaryBlue)
                Spacer()
                Text(callMonitor.state.title)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (dataStore.settings.enableBackgroundCallMonitor ? AppTheme.accentTeal : Color.secondary)
                            .opacity(0.15)
                    )
                    .foregroundColor(dataStore.settings.enableBackgroundCallMonitor ? AppTheme.accentTeal : .secondary)
                    .clipShape(Capsule())
            }

            Toggle("Chạy ngầm chờ cuộc gọi (CallKit + Audio nền)", isOn: Binding(
                get: { dataStore.settings.enableBackgroundCallMonitor },
                set: { newVal in
                    dataStore.settings.enableBackgroundCallMonitor = newVal
                    dataStore.saveSettings()
                    callMonitor.syncWithSettings(dataStore.settings)
                }
            ))
            .font(.subheadline)
            .tint(AppTheme.accentTeal)

            if dataStore.settings.enableBackgroundCallMonitor {
                Toggle("Tự động kích hoạt ghi âm khi cuộc gọi kết nối", isOn: Binding(
                    get: { dataStore.settings.autoRecordOnCall },
                    set: { newVal in
                        dataStore.settings.autoRecordOnCall = newVal
                        dataStore.saveSettings()
                        callMonitor.syncWithSettings(dataStore.settings)
                    }
                ))
                .font(.caption)
                .tint(AppTheme.primaryBlue)
            }

            if !callMonitor.lastEventMessage.isEmpty {
                Text(callMonitor.lastEventMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Text("Lưu ý iOS: Ứng dụng dùng CallKit + Audio Session chạy ngầm để phát hiện cuộc gọi và tự động kích hoạt ghi âm Micro/Loa ngoài. Khi cuộc gọi SIM/VoIP chiếm quyền phần cứng âm thanh, iOS có thể tạm ngắt luồng Micro và thông báo cho bạn.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Trạng thái ghi âm rõ ràng

    private var statusBannerCard: some View {
        let info: (color: Color, icon: String, detail: String) = {
            switch recorder.status {
            case .idle:
                return (AppTheme.primaryBlue, "mic.badge.plus", "Chọn nguồn cuộc gọi và nhấn Bắt đầu ghi âm.")
            case .recording:
                return (AppTheme.dangerRed, "record.circle.fill", "File đang lưu: \(recorder.currentFileName)")
            case .paused:
                return (AppTheme.warningAmber, "pause.circle.fill", "Đã tạm dừng. Nhấn Tiếp tục hoặc Hoàn thành.")
            case .completed:
                return (AppTheme.successGreen, "checkmark.circle.fill", lastSavedRecord?.audioFileName ?? "Bản ghi đã được lưu vào thư viện.")
            case .unsupportedSource(let msg):
                return (AppTheme.warningAmber, "exclamationmark.octagon.fill", msg)
            case .error(let msg):
                return (AppTheme.dangerRed, "xmark.octagon.fill", msg)
            }
        }()

        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: info.icon)
                .font(.title2)
                .foregroundColor(info.color)

            VStack(alignment: .leading, spacing: 4) {
                Text(recorder.status.title)
                    .font(.headline)
                    .foregroundColor(info.color)
                Text(info.detail)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if case .completed = recorder.status, let saved = lastSavedRecord {
                    Button("Mở trình phát & AI") {
                        onOpenRecord(saved)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppTheme.vibrantBlue)
                    .padding(.top, 2)
                }
            }
            Spacer()
        }
        .flatCard(cornerRadius: 14, padding: 14)
    }

    // MARK: - Đồng hồ & Sóng âm trực tiếp

    private var liveRecorderCard: some View {
        VStack(spacing: 18) {
            Text(formatElapsed(recorder.elapsedTime))
                .font(.system(size: 46, weight: .bold, design: .monospaced))
                .foregroundColor(recorder.status == .recording ? AppTheme.dangerRed : .primary)

            // Sóng âm trực tiếp
            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(recorder.liveLevels.enumerated()), id: \.offset) { _, level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(recorder.status == .recording ? AppTheme.accentTeal : AppTheme.primaryBlue.opacity(0.25))
                        .frame(width: 4, height: max(6, CGFloat(level) * 56))
                }
            }
            .frame(height: 60)

            // Xác nhận đồng ý ghi âm minh bạch
            if !recorder.status.isActive {
                Toggle(isOn: $hasParticipantConsent) {
                    Text("Tôi xác nhận người tham gia đã được thông báo và đồng ý ghi âm")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .tint(AppTheme.accentTeal)
            }

            // Nút điều khiển ghi âm
            HStack(spacing: 16) {
                if !recorder.status.isActive {
                    Button {
                        if selectedCaptureMethod == .importedFile {
                            showImportPicker = true
                            return
                        }
                        if selectedCaptureMethod != .internalAttempt && !hasParticipantConsent {
                            alertMessage = "Vui lòng xác nhận sự đồng ý của các bên tham gia trước khi bắt đầu ghi âm."
                            showAlert = true
                            return
                        }
                        Task {
                            let tags = tagsText
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            await recorder.startRecording(
                                source: selectedSource,
                                captureMethod: selectedCaptureMethod,
                                contact: selectedContact,
                                contactName: contactName,
                                phoneNumber: phoneNumber,
                                zaloName: zaloName,
                                facebookName: facebookName,
                                notes: notes,
                                tags: tags,
                                dataStore: dataStore
                            )
                        }
                    } label: {
                        Label(
                            selectedCaptureMethod == .importedFile ? "Chọn file để nhập" : "Bắt đầu ghi âm",
                            systemImage: selectedCaptureMethod == .importedFile ? "square.and.arrow.down.fill" : "mic.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.primaryBlue)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                } else {
                    Button {
                        if recorder.status == .recording {
                            recorder.pauseRecording()
                        } else {
                            recorder.resumeRecording(dataStore: dataStore)
                        }
                    } label: {
                        Label(
                            recorder.status == .recording ? "Tạm dừng" : "Tiếp tục",
                            systemImage: recorder.status == .recording ? "pause.fill" : "play.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.warningAmber)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button {
                        lastSavedRecord = recorder.stopAndSave(dataStore: dataStore)
                    } label: {
                        Label("Hoàn thành", systemImage: "stop.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.dangerRed)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .flatCard(cornerRadius: 18, padding: 18)
    }

    // MARK: - Chọn nguồn cuộc gọi & Phương thức thu âm

    private var sourceAndMethodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nguồn cuộc gọi & Phương thức")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([CallSource.microphone, .sim, .zalo, .messenger, .voip]) { source in
                        Button {
                            selectedSource = source
                            if !source.supportsInternalSystemCapture && selectedCaptureMethod == .microphone {
                                selectedCaptureMethod = .speakerphoneMic
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: source.iconName)
                                Text(source.displayName)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selectedSource == source ? source.badgeColor : source.badgeColor.opacity(0.1))
                            .foregroundColor(selectedSource == source ? .white : source.badgeColor)
                            .clipShape(Capsule())
                        }
                        .disabled(recorder.status.isActive)
                    }
                }
            }

            Picker("Phương thức", selection: $selectedCaptureMethod) {
                ForEach(CaptureMethod.allCases) { method in
                    Text(method.rawValue).tag(method)
                }
            }
            .pickerStyle(.menu)
            .disabled(recorder.status.isActive)

            Text(selectedSource.capabilitySummary)
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.primaryBlue.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Thông tin liên hệ trước/trong khi ghi

    private var metadataFormCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Thông tin bản ghi")
                    .font(.headline)
                Spacer()
                if !dataStore.contacts.isEmpty {
                    Menu("Chọn từ danh bạ") {
                        Button("Không chọn") { selectedContact = nil }
                        ForEach(dataStore.contacts) { c in
                            Button(c.fullName) {
                                selectedContact = c
                                contactName = c.fullName
                                phoneNumber = c.primaryPhone
                                zaloName = c.zaloName
                                facebookName = c.facebookName
                            }
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            TextField("Tên người liên hệ", text: $contactName)
                .textFieldStyle(.roundedBorder)
            TextField("Số điện thoại", text: $phoneNumber)
                .keyboardType(.phonePad)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                TextField("Tên Zalo", text: $zaloName)
                    .textFieldStyle(.roundedBorder)
                TextField("Tên Facebook", text: $facebookName)
                    .textFieldStyle(.roundedBorder)
            }

            TextField("Nhãn phân loại (vd: Khách hàng, Đặt hàng)", text: $tagsText)
                .textFieldStyle(.roundedBorder)
            TextField("Ghi chú nhanh...", text: $notes)
                .textFieldStyle(.roundedBorder)
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    private var iOSCapabilitySheet: some View {
        NavigationView {
            List {
                Section("Khả năng ghi âm hợp lệ trên iOS") {
                    ForEach(CallSource.allCases) { src in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(src.displayName, systemImage: src.iconName)
                                    .font(.headline)
                                    .foregroundColor(src.badgeColor)
                                Spacer()
                                Text(src.supportsInternalSystemCapture ? "Hỗ trợ trực tiếp" : "Giới hạn iOS")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background((src.supportsInternalSystemCapture ? AppTheme.successGreen : AppTheme.warningAmber).opacity(0.15))
                                    .foregroundColor(src.supportsInternalSystemCapture ? AppTheme.successGreen : AppTheme.warningAmber)
                                    .clipShape(Capsule())
                            }
                            Text(src.capabilitySummary)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Giới hạn & Giải pháp iOS")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { showCapabilitySheet = false }
                }
            }
        }
    }

    private func formatElapsed(_ t: TimeInterval) -> String {
        let total = max(0, Int(t))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}
