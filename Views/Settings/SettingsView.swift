import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var security = SecurityService.shared

    @State private var showSetPinSheet = false
    @State private var newPin = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var showRestorePicker = false
    @State private var alertMessage: String?
    @State private var showAlert = false

    private var appVersion: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(ver) (\(build))"
    }

    var body: some View {
        NavigationView {
            Form {
                // 1. Ghi âm & Lưu trữ
                Section("Chất lượng & Định dạng ghi âm") {
                    Picker("Chất lượng ghi âm", selection: $dataStore.settings.recordingQuality) {
                        ForEach(RecordingQuality.allCases) { q in
                            Text(q.rawValue).tag(q)
                        }
                    }
                    Picker("Định dạng âm thanh", selection: $dataStore.settings.audioFormat) {
                        ForEach(AudioFormatOption.allCases) { fmt in
                            Text(fmt.rawValue).tag(fmt)
                        }
                    }
                    HStack {
                        Text("Thư mục lưu trữ")
                        Spacer()
                        Text(dataStore.settings.preferredStorageFolderName)
                            .foregroundColor(.secondary)
                    }
                }

                // 1b. Chạy ngầm & Tự động ghi âm cuộc gọi
                Section("Chạy ngầm & Tự động ghi âm cuộc gọi") {
                    Toggle("Chạy ngầm chờ cuộc gọi (CallKit)", isOn: $dataStore.settings.enableBackgroundCallMonitor)
                    Toggle("Tự động ghi âm khi cuộc gọi kết nối", isOn: $dataStore.settings.autoRecordOnCall)
                        .disabled(!dataStore.settings.enableBackgroundCallMonitor)
                    Toggle("Thông báo khi phát hiện cuộc gọi", isOn: $dataStore.settings.notifyOnCallDetected)
                        .disabled(!dataStore.settings.enableBackgroundCallMonitor)
                    Text("Giữ phiên âm thanh nền hợp lệ để phát hiện cuộc gọi đến qua CallKit và tự động kích hoạt ghi âm Micro/Loa ngoài (hoặc thông báo nếu iOS tạm khóa Micro trong lúc gọi).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // 2. Giao diện & Ngôn ngữ
                Section("Giao diện & Ngôn ngữ") {
                    Picker("Chế độ giao diện", selection: $dataStore.settings.appearanceMode) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    HStack {
                        Text("Ngôn ngữ")
                        Spacer()
                        Text(dataStore.settings.appLanguage)
                            .foregroundColor(.secondary)
                    }
                }

                // 3. Bảo mật & Quyền riêng tư
                Section("Bảo mật & Quyền riêng tư") {
                    Toggle("Khóa bằng \(security.biometricTypeName)", isOn: $dataStore.settings.enableFaceID)
                    Toggle("Tự động khóa khi thoát ứng dụng", isOn: $dataStore.settings.autoLockOnBackground)
                    Toggle("Ẩn nội dung bản ghi khi xem trước", isOn: $dataStore.settings.hidePreviewContent)
                    Toggle("Mã hóa file âm thanh (AES-GCM)", isOn: $dataStore.settings.encryptSensitiveFiles)

                    Button(security.hasPasscode ? "Đổi mật khẩu ứng dụng (4 số)" : "Thiết lập mật khẩu dự phòng (4 số)") {
                        newPin = ""
                        showSetPinSheet = true
                    }

                    if security.hasPasscode {
                        Button("Xóa mật khẩu dự phòng", role: .destructive) {
                            security.removePasscode()
                        }
                    }
                }

                // 4. AI & Quyền riêng tư
                Section("AI Tiếng Việt") {
                    Toggle("Cho phép nhận dạng đám mây nếu thiếu On-Device", isOn: $dataStore.settings.allowCloudSpeechFallback)
                    Text("Ưu tiên xử lý giọng nói và tóm tắt hoàn toàn trên thiết bị. Không tự động gửi bản ghi lên máy chủ bên ngoài.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // 5. Sao lưu & Khôi phục
                Section("Sao lưu, Xuất & iCloud Drive") {
                    Toggle("Đồng bộ iCloud Drive (khi xuất thủ công)", isOn: $dataStore.settings.enableICloudDriveSync)

                    Button {
                        createBackup()
                    } label: {
                        Label("Sao lưu toàn bộ dữ liệu (.crpbackup)", systemImage: "externaldrive.badge.plus")
                    }

                    Button {
                        showRestorePicker = true
                    } label: {
                        Label("Khôi phục từ bản sao lưu", systemImage: "arrow.counterclockwise.circle")
                    }

                    Button {
                        exportAllCSV()
                    } label: {
                        Label("Xuất toàn bộ danh sách CSV", systemImage: "tablecells")
                    }
                }

                // 6. Quản lý dung lượng
                Section("Quản lý dung lượng") {
                    HStack {
                        Text("Dung lượng bản ghi đã dùng")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: dataStore.totalUsedStorageBytes, countStyle: .file))
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Dung lượng trống trên iPhone")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: dataStore.availableDiskSpaceBytes, countStyle: .file))
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Số bản ghi trong thùng rác")
                        Spacer()
                        Text("\(dataStore.trashedRecords.count)")
                            .foregroundColor(.secondary)
                    }
                    if !dataStore.trashedRecords.isEmpty {
                        Button("Dọn sạch thùng rác ngay", role: .destructive) {
                            dataStore.emptyTrash()
                        }
                    }
                }

                // 7. Giới thiệu & Phiên bản
                Section("Giới thiệu ứng dụng") {
                    HStack {
                        Text("Tên ứng dụng")
                        Spacer()
                        Text("Call Recorder Pro")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Phiên bản")
                        Spacer()
                        Text(appVersion)
                            .foregroundColor(.secondary)
                    }
                    Text("Ứng dụng ghi âm, quản lý, tìm kiếm tiếng Việt không dấu và tóm tắt AI trên iOS. Tuân thủ nghiêm ngặt quyền riêng tư và sandbox của Apple; hỗ trợ cài đặt không cần chứng chỉ qua TrollStore trên các phiên bản iOS tương thích.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Cài đặt")
            .onChange(of: dataStore.settings) { newSettings in
                dataStore.saveSettings()
                CallMonitorService.shared.syncWithSettings(newSettings)
            }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: shareItems)
            }
            .sheet(isPresented: $showRestorePicker) {
                DocumentPickerView(contentTypes: [.data, .item]) { url in
                    do {
                        let res = try BackupExportService.shared.restoreFromBackupFile(url: url, dataStore: dataStore)
                        alertMessage = "Đã khôi phục \(res.restoredRecords) bản ghi và \(res.restoredContacts) liên hệ."
                    } catch {
                        alertMessage = "Lỗi khôi phục: \(error.localizedDescription)"
                    }
                    showAlert = true
                }
            }
            .alert("Đặt mật khẩu 4 số", isPresented: $showSetPinSheet) {
                TextField("Nhập 4 chữ số", text: $newPin)
                    .keyboardType(.numberPad)
                Button("Lưu") {
                    let digits = newPin.filter { $0.isNumber }
                    if digits.count == 4 {
                        security.setPasscode(digits)
                        alertMessage = "Đã lưu mật khẩu dự phòng."
                    } else {
                        alertMessage = "Mật khẩu phải gồm đúng 4 chữ số."
                    }
                    showAlert = true
                }
                Button("Hủy", role: .cancel) {}
            }
            .alert("Thông báo", isPresented: $showAlert) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func createBackup() {
        do {
            let url = try BackupExportService.shared.createSingleFileBackup(dataStore: dataStore)
            shareItems = [url]
            showShareSheet = true
        } catch {
            alertMessage = "Lỗi tạo sao lưu: \(error.localizedDescription)"
            showAlert = true
        }
    }

    private func exportAllCSV() {
        do {
            let url = try BackupExportService.shared.exportCSV(records: dataStore.activeRecords)
            shareItems = [url]
            showShareSheet = true
        } catch {
            alertMessage = "Lỗi xuất CSV: \(error.localizedDescription)"
            showAlert = true
        }
    }
}
