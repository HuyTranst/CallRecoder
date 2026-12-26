import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Share Sheet (AirDrop, Files, Lưu trữ)

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Document Picker (Nhập file âm thanh hoặc khôi phục sao lưu)

struct DocumentPickerView: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let first = urls.first {
                onPick(first)
            }
        }
    }
}

// MARK: - Sóng âm thanh tương tác (Waveform)

struct WaveformView: View {
    let samples: [Float]
    let progress: Double
    let bookmarks: [AudioBookmark]
    let duration: TimeInterval
    var onSeek: ((Double) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let barCount = max(1, samples.count)
            let spacing: CGFloat = 3
            let barWidth = max(2, (geo.size.width - CGFloat(barCount - 1) * spacing) / CGFloat(barCount))

            ZStack(alignment: .leading) {
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { index, sample in
                        let ratio = Double(index) / Double(barCount)
                        let isPlayed = ratio <= progress
                        RoundedRectangle(cornerRadius: barWidth / 2)
                            .fill(isPlayed ? AppTheme.accentTeal : AppTheme.primaryBlue.opacity(0.25))
                            .frame(width: barWidth, height: max(6, CGFloat(sample) * geo.size.height))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Đánh dấu các điểm bookmark trên sóng âm
                if duration > 0 {
                    ForEach(bookmarks) { bm in
                        let x = CGFloat(min(1, max(0, bm.timestamp / duration))) * geo.size.width
                        Circle()
                            .fill(bm.isAutoAI ? AppTheme.warningAmber : AppTheme.vibrantBlue)
                            .frame(width: 8, height: 8)
                            .position(x: x, y: 6)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let onSeek else { return }
                        let pct = min(1, max(0, value.location.x / max(1, geo.size.width)))
                        onSeek(pct)
                    }
            )
        }
    }
}

// MARK: - Thẻ bản ghi âm chuẩn Flat UI

struct RecordRowCard: View {
    let record: CallRecord
    var hidePreview: Bool = false
    var isSelected: Bool = false
    var selectionMode: Bool = false
    var onPlayTap: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            if selectionMode {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isSelected ? AppTheme.accentTeal : .secondary)
            }

            ZStack {
                Circle()
                    .fill(record.callSource.badgeColor.opacity(0.14))
                    .frame(width: 46, height: 46)
                Image(systemName: record.callSource.iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(record.callSource.badgeColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(hidePreview ? "Bản ghi riêng tư" : record.displayTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    if record.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                    if record.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundColor(AppTheme.accentTeal)
                    }
                }

                HStack(spacing: 8) {
                    Text(record.callSource.displayName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(record.callSource.badgeColor.opacity(0.12))
                        .foregroundColor(record.callSource.badgeColor)
                        .clipShape(Capsule())

                    Text(formatDate(record.startTime))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if !record.transcript.isEmpty {
                        Label("AI", systemImage: "text.bubble.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(AppTheme.vibrantBlue)
                    }
                }

                if !hidePreview && !record.notes.isEmpty {
                    Text(record.notes)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(record.formattedDuration)
                    .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    .foregroundColor(.primary)

                if !selectionMode, let onPlayTap {
                    Button(action: onPlayTap) {
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundColor(AppTheme.primaryBlue)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .flatCard(cornerRadius: 14, padding: 12)
    }

    private func formatDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM/yy HH:mm"
        return df.string(from: date)
    }
}

// MARK: - Thanh Mini Player nổi

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerService
    @EnvironmentObject var dataStore: DataStore
    var onOpenDetail: (CallRecord) -> Void

    var body: some View {
        if let record = player.currentRecord {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.primaryBlue.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Image(systemName: "waveform")
                        .foregroundColor(AppTheme.primaryBlue)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(dataStore.settings.hidePreviewContent ? "Đang phát bản ghi riêng tư" : record.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(formatTime(player.currentTime)) / \(formatTime(player.duration)) • \(String(format: "%.2gx", player.playbackRate))")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundColor(AppTheme.primaryBlue)
                        .frame(width: 34, height: 34)
                }

                Button {
                    player.stop()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.accentTeal.opacity(0.35), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .onTapGesture {
                onOpenDetail(record)
            }
        }
    }

    private func formatTime(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Màn hình khóa Face ID & Mật khẩu dự phòng

struct LockScreenView: View {
    @ObservedObject var security = SecurityService.shared
    @EnvironmentObject var dataStore: DataStore
    @State private var enteredPin: String = ""
    @State private var wrongPin: Bool = false

    var body: some View {
        ZStack {
            AppTheme.backgroundDark.ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(AppTheme.accentTeal.opacity(0.18))
                        .frame(width: 88, height: 88)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40))
                        .foregroundColor(AppTheme.accentTeal)
                }

                VStack(spacing: 6) {
                    Text("Call Recorder Pro")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Text("Ứng dụng đã được khóa bảo mật")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.7))
                }

                if security.hasPasscode {
                    HStack(spacing: 16) {
                        ForEach(0..<4, id: \.self) { idx in
                            Circle()
                                .fill(idx < enteredPin.count ? AppTheme.accentTeal : Color.white.opacity(0.25))
                                .frame(width: 14, height: 14)
                        }
                    }
                    .padding(.vertical, 8)

                    if wrongPin {
                        Text("Mật khẩu không đúng, vui lòng thử lại")
                            .font(.caption)
                            .foregroundColor(.red)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 3), spacing: 16) {
                        ForEach(1...9, id: \.self) { num in
                            pinButton("\(num)")
                        }
                        if dataStore.settings.enableFaceID {
                            Button {
                                security.authenticateWithBiometrics()
                            } label: {
                                Image(systemName: "faceid")
                                    .font(.title2)
                                    .foregroundColor(AppTheme.accentTeal)
                                    .frame(width: 68, height: 68)
                                    .background(Color.white.opacity(0.08))
                                    .clipShape(Circle())
                            }
                        } else {
                            Color.clear.frame(width: 68, height: 68)
                        }

                        pinButton("0")

                        Button {
                            if !enteredPin.isEmpty { enteredPin.removeLast() }
                        } label: {
                            Image(systemName: "delete.left")
                                .font(.title3)
                                .foregroundColor(.white)
                                .frame(width: 68, height: 68)
                                .background(Color.white.opacity(0.08))
                                .clipShape(Circle())
                        }
                    }
                    .frame(maxWidth: 260)
                }

                if dataStore.settings.enableFaceID {
                    Button {
                        security.authenticateWithBiometrics()
                    } label: {
                        Label("Mở khóa bằng \(security.biometricTypeName)", systemImage: "faceid")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(AppTheme.vibrantBlue)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                if let err = security.biometricErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                Spacer()
            }
            .padding()
        }
        .onAppear {
            if dataStore.settings.enableFaceID {
                security.authenticateWithBiometrics()
            }
        }
    }

    private func pinButton(_ digit: String) -> some View {
        Button {
            wrongPin = false
            guard enteredPin.count < 4 else { return }
            enteredPin.append(digit)
            if enteredPin.count == 4 {
                if !security.verifyPasscode(enteredPin) {
                    wrongPin = true
                    enteredPin = ""
                }
            }
        } label: {
            Text(digit)
                .font(.title2.weight(.semibold))
                .foregroundColor(.white)
                .frame(width: 68, height: 68)
                .background(Color.white.opacity(0.12))
                .clipShape(Circle())
        }
    }
}
