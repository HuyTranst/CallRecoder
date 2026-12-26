import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var player = AudioPlayerService.shared
    @Environment(\.colorScheme) private var colorScheme

    @Binding var selectedTab: Int
    var onOpenRecord: (CallRecord) -> Void

    @State private var showImportPicker = false
    @State private var importMessage: String?
    @State private var showImportAlert = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    // Cảnh báo dung lượng nếu thấp
                    if let warning = dataStore.storageWarningMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(AppTheme.warningAmber)
                            Text(warning)
                                .font(.caption)
                                .foregroundColor(.primary)
                            Spacer()
                        }
                        .flatCard(cornerRadius: 12, padding: 12)
                    }

                    // Banner thao tác nhanh
                    quickActionsHero

                    // Lưới 4 thẻ thống kê Dashboard
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        statCard(
                            title: "Tổng bản ghi",
                            value: "\(dataStore.activeRecords.count)",
                            icon: "tray.full.fill",
                            color: AppTheme.primaryBlue
                        )
                        statCard(
                            title: "Tổng thời gian",
                            value: formatTotalDuration(dataStore.totalRecordingDuration),
                            icon: "clock.fill",
                            color: AppTheme.accentTeal
                        )
                        statCard(
                            title: "Hôm nay",
                            value: "\(dataStore.todayRecordsCount)",
                            icon: "calendar.badge.clock",
                            color: AppTheme.vibrantBlue
                        )
                        statCard(
                            title: "Tháng này",
                            value: "\(dataStore.thisMonthRecordsCount)",
                            icon: "chart.bar.fill",
                            color: AppTheme.successGreen
                        )
                    }

                    // Bản ghi gần đây
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Bản ghi gần đây")
                                .font(.headline)
                            Spacer()
                            Button("Xem tất cả") {
                                selectedTab = 3
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(AppTheme.vibrantBlue)
                        }

                        if dataStore.activeRecords.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 36))
                                    .foregroundColor(AppTheme.accentTeal)
                                Text("Chưa có bản ghi nào")
                                    .font(.headline)
                                Text("Nhấn \"Ghi âm nhanh\" hoặc \"Nhập file\" để bắt đầu lưu trữ và quản lý cuộc gọi.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .flatCard(cornerRadius: 16, padding: 24)
                        } else {
                            ForEach(dataStore.activeRecords.prefix(6)) { record in
                                RecordRowCard(
                                    record: record,
                                    hidePreview: dataStore.settings.hidePreviewContent,
                                    onPlayTap: {
                                        player.play(record: record, inQueue: dataStore.activeRecords, dataStore: dataStore)
                                    }
                                )
                                .onTapGesture {
                                    onOpenRecord(record)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(AppTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Call Recorder Pro")
            .sheet(isPresented: $showImportPicker) {
                DocumentPickerView(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav]) { url in
                    Task {
                        do {
                            let imported = try await AudioRecorderService.shared.importAudioFile(
                                from: url,
                                source: .imported,
                                dataStore: dataStore
                            )
                            importMessage = "Đã nhập thành công: \(imported.audioFileName)"
                        } catch {
                            importMessage = "Lỗi nhập file: \(error.localizedDescription)"
                        }
                        showImportAlert = true
                    }
                }
            }
            .alert("Nhập tệp âm thanh", isPresented: $showImportAlert) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private var quickActionsHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quản lý cuộc gọi chuyên nghiệp")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("Lưu trữ an toàn • Tìm kiếm không dấu • AI Tiếng Việt")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.82))
                }
                Spacer()
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 34))
                    .foregroundColor(AppTheme.accentTeal)
            }

            HStack(spacing: 10) {
                Button {
                    selectedTab = 1
                } label: {
                    Label("Ghi âm nhanh", systemImage: "mic.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(AppTheme.accentTeal)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    selectedTab = 2
                } label: {
                    Label("Tìm kiếm", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.white.opacity(0.18))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    showImportPicker = true
                } label: {
                    Label("Nhập file", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.white.opacity(0.18))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [AppTheme.primaryBlue, Color(hex: "063168")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func statCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundColor(color)
                    .padding(8)
                    .background(color.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer()
            }
            Text(value)
                .font(.title2.bold())
                .foregroundColor(.primary)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    private func formatTotalDuration(_ total: TimeInterval) -> String {
        let secs = Int(total)
        let h = secs / 3600
        let m = (secs % 3600) / 60
        if h > 0 { return "\(h)g \(m)p" }
        return "\(m) phút"
    }
}
