import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

struct RecordDetailPlayerView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var player = AudioPlayerService.shared
    @ObservedObject var speechAI = SpeechAIService.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State var record: CallRecord

    @State private var showEditSheet = false
    @State private var showTrimSheet = false
    @State private var showAttachAudioPicker = false
    @State private var showBookmarkPrompt = false
    @State private var newBookmarkTitle = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var alertMessage: String?
    @State private var showAlert = false

    private var isCurrentPlayingRecord: Bool {
        player.currentRecord?.id == record.id
    }

    private var displayCurrentTime: TimeInterval {
        isCurrentPlayingRecord ? player.currentTime : 0
    }

    private var displayDuration: TimeInterval {
        isCurrentPlayingRecord && player.duration > 0 ? player.duration : max(1, record.duration)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    if record.audioFileName.isEmpty || record.fileSizeBytes == 0 {
                        attachAudioPromptCard
                    }
                    playerCard
                    bookmarksCard
                    aiTranscriptCard
                    metadataDetailsCard
                }
                .padding()
            }
            .background(AppTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Chi tiết bản ghi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("Chỉnh sửa thông tin", systemImage: "pencil")
                        }
                        Button {
                            showTrimSheet = true
                        } label: {
                            Label("Cắt đoạn âm thanh", systemImage: "scissors")
                        }
                        Button {
                            exportAudio()
                        } label: {
                            Label("Xuất file M4A (AirDrop/Files)", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            exportTXT()
                        } label: {
                            Label("Xuất bản chép lời TXT", systemImage: "doc.text")
                        }
                        Button(role: .destructive) {
                            dataStore.moveToTrash(record)
                            dismiss()
                        } label: {
                            Label("Xóa bản ghi", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showEditSheet) {
                EditRecordMetadataSheet(record: $record) { updated in
                    dataStore.updateRecord(updated)
                }
            }
            .sheet(isPresented: $showTrimSheet) {
                AudioTrimSheet(record: record) { trimmed in
                    alertMessage = "Đã lưu đoạn cắt mới: \(trimmed.audioFileName)"
                    showAlert = true
                }
            }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: shareItems)
            }
            .sheet(isPresented: $showAttachAudioPicker) {
                DocumentPickerView(contentTypes: [.audio, .mpeg4Audio, .mp3, .wav]) { url in
                    Task {
                        do {
                            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
                            let fileName = dataStore.uniqueAudioFileName(
                                date: record.startTime,
                                contactName: record.contactName,
                                source: record.callSource,
                                fileExtension: ext
                            )
                            let destURL = dataStore.recordingsDirectory.appendingPathComponent(fileName)
                            if FileManager.default.fileExists(atPath: destURL.path) {
                                try FileManager.default.removeItem(at: destURL)
                            }
                            try FileManager.default.copyItem(at: url, to: destURL)
                            let asset = AVURLAsset(url: destURL)
                            let cmDur = try await asset.load(.duration)
                            let secs = CMTimeGetSeconds(cmDur).isFinite ? max(0, CMTimeGetSeconds(cmDur)) : record.duration
                            if dataStore.settings.encryptSensitiveFiles {
                                try? SecurityService.shared.encryptFile(at: destURL)
                                record.isEncrypted = true
                            }
                            let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path)
                            record.audioFileName = fileName
                            record.audioFormat = ext
                            record.fileSizeBytes = (attrs?[.size] as? Int64) ?? 0
                            record.duration = secs
                            record.tags.removeAll { $0 == "iOS chặn Mic" }
                            dataStore.updateRecord(record)
                            alertMessage = "Đã gắn tệp âm thanh: \(fileName)"
                        } catch {
                            alertMessage = "Không thể gắn tệp: \(error.localizedDescription)"
                        }
                        showAlert = true
                    }
                }
            }
            .alert("Đánh dấu đoạn quan trọng", isPresented: $showBookmarkPrompt) {
                TextField("Tên đoạn đánh dấu", text: $newBookmarkTitle)
                Button("Lưu") {
                    let bm = AudioBookmark(
                        timestamp: displayCurrentTime,
                        title: newBookmarkTitle.isEmpty ? "Đoạn quan trọng (\(formatTime(displayCurrentTime)))" : newBookmarkTitle
                    )
                    record.bookmarks.append(bm)
                    record.bookmarks.sort { $0.timestamp < $1.timestamp }
                    dataStore.updateRecord(record)
                    newBookmarkTitle = ""
                }
                Button("Hủy", role: .cancel) { newBookmarkTitle = "" }
            }
            .alert("Thông báo", isPresented: $showAlert) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    // MARK: - Header

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(record.callSource.badgeColor.opacity(0.15))
                    .frame(width: 56, height: 56)
                Image(systemName: record.callSource.iconName)
                    .font(.title2)
                    .foregroundColor(record.callSource.badgeColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(record.displayTitle)
                    .font(.title3.bold())
                Text("\(record.callSource.displayName) • \(record.formattedDuration) • \(record.formattedFileSize)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if !record.phoneNumber.isEmpty {
                    Text(record.phoneNumber)
                        .font(.caption.monospaced())
                        .foregroundColor(AppTheme.vibrantBlue)
                }
            }

            Spacer()

            Button {
                record.isFavorite.toggle()
                dataStore.updateRecord(record)
            } label: {
                Image(systemName: record.isFavorite ? "star.fill" : "star")
                    .font(.title2)
                    .foregroundColor(record.isFavorite ? .orange : .secondary)
            }
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Gắn file âm thanh nếu bản ghi chưa có audio

    private var attachAudioPromptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Cuộc gọi chưa có tệp âm thanh", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundColor(AppTheme.warningAmber)
            Text("iOS đã chặn quyền truy cập Micro khi cuộc gọi SIM/VoIP diễn ra. Bạn có thể gắn tệp ghi âm từ Files, Voice Memos hoặc tính năng ghi âm gốc của iOS 18.1+ vào bản ghi này.")
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                showAttachAudioPicker = true
            } label: {
                Label("Gắn file âm thanh ngay", systemImage: "square.and.arrow.down.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.primaryBlue)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Trình phát âm thanh & Sóng âm

    private var playerCard: some View {
        VStack(spacing: 16) {
            WaveformView(
                samples: isCurrentPlayingRecord ? player.waveformSamples : Array(repeating: 0.28, count: 64),
                progress: displayDuration > 0 ? displayCurrentTime / displayDuration : 0,
                bookmarks: record.bookmarks,
                duration: displayDuration
            ) { pct in
                if !isCurrentPlayingRecord {
                    player.play(record: record, inQueue: dataStore.activeRecords, dataStore: dataStore)
                }
                player.seek(to: pct * displayDuration)
            }
            .frame(height: 68)

            Slider(
                value: Binding(
                    get: { displayCurrentTime },
                    set: { newVal in
                        if !isCurrentPlayingRecord {
                            player.play(record: record, inQueue: dataStore.activeRecords, dataStore: dataStore)
                        }
                        player.seek(to: newVal)
                    }
                ),
                in: 0...displayDuration
            )
            .tint(AppTheme.accentTeal)

            HStack {
                Text(formatTime(displayCurrentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                Spacer()
                Text(formatTime(displayDuration))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            // Điều khiển phát
            HStack(spacing: 24) {
                Button {
                    player.playPrevious(dataStore: dataStore)
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3)
                }

                Button {
                    player.skip(by: -15)
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.title2)
                }

                Button {
                    if isCurrentPlayingRecord {
                        player.togglePlayPause()
                    } else {
                        player.play(record: record, inQueue: dataStore.activeRecords, dataStore: dataStore)
                    }
                } label: {
                    Image(systemName: (isCurrentPlayingRecord && player.isPlaying) ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 54))
                        .foregroundColor(AppTheme.primaryBlue)
                }

                Button {
                    player.skip(by: 15)
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.title2)
                }

                Button {
                    player.playNext(dataStore: dataStore)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title3)
                }
            }
            .foregroundColor(.primary)

            // Tốc độ phát & Đánh dấu & Cắt
            HStack {
                Menu {
                    ForEach(AudioPlayerService.supportedRates, id: \.self) { rate in
                        Button("\(String(format: "%.2gx", rate))") {
                            player.setPlaybackRate(rate)
                        }
                    }
                } label: {
                    Text("Tốc độ \(String(format: "%.2gx", player.playbackRate))")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.primaryBlue.opacity(0.12))
                        .foregroundColor(AppTheme.primaryBlue)
                        .clipShape(Capsule())
                }

                Spacer()

                Button {
                    showBookmarkPrompt = true
                } label: {
                    Label("Đánh dấu", systemImage: "bookmark.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.accentTeal.opacity(0.14))
                        .foregroundColor(AppTheme.accentTeal)
                        .clipShape(Capsule())
                }

                Button {
                    showTrimSheet = true
                } label: {
                    Label("Cắt đoạn", systemImage: "scissors")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.vibrantBlue.opacity(0.12))
                        .foregroundColor(AppTheme.vibrantBlue)
                        .clipShape(Capsule())
                }
            }
        }
        .flatCard(cornerRadius: 18, padding: 16)
    }

    // MARK: - Đánh dấu đoạn quan trọng

    private var bookmarksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Đoạn âm thanh đánh dấu (\(record.bookmarks.count))", systemImage: "bookmark.circle.fill")
                    .font(.headline)
                Spacer()
            }

            if record.bookmarks.isEmpty {
                Text("Chưa có đoạn đánh dấu nào. Nhấn \"Đánh dấu\" khi đang nghe hoặc chạy AI phân tích.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(record.bookmarks) { bm in
                    HStack {
                        Button {
                            if !isCurrentPlayingRecord {
                                player.play(record: record, inQueue: dataStore.activeRecords, dataStore: dataStore)
                            }
                            player.seek(to: bm.timestamp)
                        } label: {
                            HStack(spacing: 8) {
                                Text(formatTime(bm.timestamp))
                                    .font(.caption.monospacedDigit().bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.accentTeal.opacity(0.16))
                                    .foregroundColor(AppTheme.accentTeal)
                                    .clipShape(Capsule())
                                Text(bm.title)
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                            }
                        }
                        Spacer()
                        Button(role: .destructive) {
                            record.bookmarks.removeAll { $0.id == bm.id }
                            dataStore.updateRecord(record)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - AI Chuyển giọng nói thành văn bản & Tóm tắt

    private var aiTranscriptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Trợ lý AI (Tiếng Việt On-Device)", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundColor(AppTheme.primaryBlue)
                Spacer()
                Button {
                    runAIAnalysis()
                } label: {
                    if speechAI.isProcessing {
                        ProgressView()
                    } else {
                        Text(record.transcript.isEmpty ? "Chuyển văn bản" : "Phân tích lại")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.primaryBlue)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                .disabled(speechAI.isProcessing)
            }

            if speechAI.isProcessing && !speechAI.statusMessage.isEmpty {
                Text(speechAI.statusMessage)
                    .font(.caption)
                    .foregroundColor(AppTheme.accentTeal)
            }

            if !record.detectedTopics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(record.detectedTopics, id: \.self) { topic in
                            Text(topic)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(AppTheme.vibrantBlue.opacity(0.12))
                                .foregroundColor(AppTheme.vibrantBlue)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            if !record.summary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tóm tắt cuộc trò chuyện")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                    Text(record.summary)
                        .font(.subheadline)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.accentTeal.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if !record.transcript.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Nội dung văn bản")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Tạo ghi chú từ AI") {
                            let nlp = SpeechAIService.analyzeText(record.transcript)
                            if record.notes.isEmpty {
                                record.notes = nlp.generatedNote
                            } else {
                                record.notes += "\n\n" + nlp.generatedNote
                            }
                            dataStore.updateRecord(record)
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppTheme.accentTeal)
                    }
                    Text(record.transcript)
                        .font(.subheadline)
                        .textSelection(.enabled)
                }
            } else {
                Text("Nhấn \"Chuyển văn bản\" để nhận dạng giọng nói tiếng Việt, tóm tắt nội dung và đánh dấu các đoạn hội thoại quan trọng.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Chi tiết hồ sơ bản ghi

    private var metadataDetailsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Thông tin lưu trữ")
                    .font(.headline)
                Spacer()
                Button("Sửa") { showEditSheet = true }
                    .font(.caption.weight(.semibold))
            }
            detailRow("Tên tệp gốc", record.audioFileName)
            detailRow("Zalo", record.zaloName.isEmpty ? "Chưa gắn" : record.zaloName)
            detailRow("Facebook", record.facebookName.isEmpty ? "Chưa gắn" : record.facebookName)
            detailRow("Nhãn", record.tags.isEmpty ? "Không có" : record.tags.joined(separator: ", "))
            detailRow("Ghi chú", record.notes.isEmpty ? "Không có" : record.notes)
        }
        .flatCard(cornerRadius: 16, padding: 14)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundColor(.primary)
            Spacer()
        }
    }

    private func runAIAnalysis() {
        Task {
            do {
                let res = try await speechAI.transcribeAndAnalyze(record: record, dataStore: dataStore)
                record.transcript = res.transcript
                record.summary = res.summary
                record.detectedTopics = res.topics
                for bm in res.suggestedBookmarks where !record.bookmarks.contains(where: { abs($0.timestamp - bm.timestamp) < 5 }) {
                    record.bookmarks.append(bm)
                }
                record.bookmarks.sort { $0.timestamp < $1.timestamp }
                dataStore.updateRecord(record)
            } catch {
                alertMessage = error.localizedDescription
                showAlert = true
            }
        }
    }

    private func exportAudio() {
        do {
            let url = try BackupExportService.shared.prepareShareableAudioURL(for: record, dataStore: dataStore)
            shareItems = [url]
            showShareSheet = true
        } catch {
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func exportTXT() {
        do {
            let url = try BackupExportService.shared.exportTranscriptTXT(record: record)
            shareItems = [url]
            showShareSheet = true
        } catch {
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func formatTime(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - Sheet chỉnh sửa thông tin bản ghi

struct EditRecordMetadataSheet: View {
    @Binding var record: CallRecord
    var onSave: (CallRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var phone: String = ""
    @State private var zalo: String = ""
    @State private var facebook: String = ""
    @State private var tagsText: String = ""
    @State private var notes: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section("Thông tin liên hệ") {
                    TextField("Tên người liên hệ", text: $name)
                    TextField("Số điện thoại", text: $phone)
                        .keyboardType(.phonePad)
                    TextField("Tài khoản Zalo", text: $zalo)
                    TextField("Tài khoản Facebook", text: $facebook)
                }
                Section("Phân loại & Ghi chú") {
                    TextField("Nhãn (phân cách bằng dấu phẩy)", text: $tagsText)
                    TextEditor(text: $notes)
                        .frame(minHeight: 100)
                }
            }
            .navigationTitle("Sửa bản ghi")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Lưu") {
                        record.contactName = name
                        record.phoneNumber = phone
                        record.zaloName = zalo
                        record.facebookName = facebook
                        record.tags = tagsText
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        record.notes = notes
                        onSave(record)
                        dismiss()
                    }
                    .font(.headline)
                }
            }
            .onAppear {
                name = record.contactName
                phone = record.phoneNumber
                zalo = record.zaloName
                facebook = record.facebookName
                tagsText = record.tags.joined(separator: ", ")
                notes = record.notes
            }
        }
    }
}

// MARK: - Sheet cắt đoạn âm thanh

struct AudioTrimSheet: View {
    @EnvironmentObject var dataStore: DataStore
    let record: CallRecord
    var onTrimmed: (CallRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 10
    @State private var newTitle: String = ""
    @State private var isTrimming = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationView {
            Form {
                Section("Chọn khoảng thời gian cắt") {
                    let maxSec = max(1, record.duration)
                    VStack(alignment: .leading) {
                        Text("Bắt đầu: \(Int(startSeconds)) giây")
                        Slider(value: $startSeconds, in: 0...max(0, endSeconds - 1))
                    }
                    VStack(alignment: .leading) {
                        Text("Kết thúc: \(Int(endSeconds)) giây")
                        Slider(value: $endSeconds, in: min(maxSec, startSeconds + 1)...maxSec)
                    }
                }
                Section("Tên bản ghi mới") {
                    TextField("Mặc định: \(record.displayTitle)_Cat", text: $newTitle)
                }
                if let errorMsg {
                    Text(errorMsg).foregroundColor(.red).font(.caption)
                }
            }
            .navigationTitle("Cắt & Lưu đoạn âm thanh")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isTrimming ? "Đang cắt..." : "Lưu đoạn cắt") {
                        isTrimming = true
                        Task {
                            do {
                                let trimmed = try await AudioPlayerService.shared.trimAndSave(
                                    record: record,
                                    startTime: startSeconds,
                                    endTime: endSeconds,
                                    newContactTitle: newTitle,
                                    dataStore: dataStore
                                )
                                onTrimmed(trimmed)
                                dismiss()
                            } catch {
                                errorMsg = error.localizedDescription
                                isTrimming = false
                            }
                        }
                    }
                    .disabled(isTrimming)
                }
            }
            .onAppear {
                endSeconds = max(1, record.duration)
            }
        }
    }
}
