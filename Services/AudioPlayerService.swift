import Foundation
import AVFoundation
import MediaPlayer

/// Trình phát âm thanh chuyên nghiệp: tốc độ 0.5x-2x, phát nền, màn hình khóa, sóng âm & cắt âm thanh
@MainActor
final class AudioPlayerService: NSObject, ObservableObject {
    static let shared = AudioPlayerService()

    @Published var currentRecord: CallRecord?
    @Published var isPlaying: Bool = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var playbackRate: Float = 1.0
    @Published var waveformSamples: [Float] = Array(repeating: 0.25, count: 64)
    @Published var queue: [CallRecord] = []
    @Published var currentIndex: Int = 0
    @Published var errorMessage: String?

    static let supportedRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var tempDecryptedURL: URL?

    private override init() {
        super.init()
        setupRemoteCommands()
    }

    // MARK: - Phát đơn lẻ hoặc danh sách liên tục

    func play(record: CallRecord, inQueue list: [CallRecord]? = nil, dataStore: DataStore) {
        if let list, !list.isEmpty {
            queue = list
            currentIndex = list.firstIndex(where: { $0.id == record.id }) ?? 0
        } else {
            queue = [record]
            currentIndex = 0
        }
        loadAndPlay(record: record, dataStore: dataStore)
    }

    private func loadAndPlay(record: CallRecord, dataStore: DataStore) {
        stopInternal(clearQueue: false)
        errorMessage = nil

        let sourceURL = dataStore.audioURL(for: record)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            errorMessage = "Không tìm thấy tệp âm thanh: \(record.audioFileName)"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.allowBluetooth, .allowBluetoothA2DP])
            try session.setActive(true)

            let playableURL: URL
            if record.isEncrypted {
                let decryptedURL = try SecurityService.shared.decryptFileToTemporaryURL(
                    at: sourceURL,
                    fileExtension: record.audioFormat
                )
                tempDecryptedURL = decryptedURL
                playableURL = decryptedURL
            } else {
                playableURL = sourceURL
            }

            let audioPlayer = try AVAudioPlayer(contentsOf: playableURL)
            audioPlayer.delegate = self
            audioPlayer.enableRate = true
            audioPlayer.rate = playbackRate
            audioPlayer.prepareToPlay()

            player = audioPlayer
            currentRecord = record
            duration = audioPlayer.duration > 0 ? audioPlayer.duration : record.duration
            currentTime = 0

            audioPlayer.play()
            isPlaying = true
            startProgressTimer()
            updateNowPlayingInfo()
            extractWaveform(from: playableURL)
        } catch {
            errorMessage = "Không thể phát âm thanh: \(error.localizedDescription)"
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            progressTimer?.invalidate()
        } else {
            player.rate = playbackRate
            player.play()
            isPlaying = true
            startProgressTimer()
        }
        updateNowPlayingInfo()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = max(0, min(time, duration))
        player.currentTime = clamped
        currentTime = clamped
        updateNowPlayingInfo()
    }

    func skip(by seconds: TimeInterval) {
        seek(to: currentTime + seconds)
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        player?.rate = rate
        updateNowPlayingInfo()
    }

    func playNext(dataStore: DataStore) {
        guard !queue.isEmpty, currentIndex + 1 < queue.count else {
            isPlaying = false
            currentTime = 0
            player?.currentTime = 0
            updateNowPlayingInfo()
            return
        }
        currentIndex += 1
        loadAndPlay(record: queue[currentIndex], dataStore: dataStore)
    }

    func playPrevious(dataStore: DataStore) {
        guard !queue.isEmpty, currentIndex - 1 >= 0 else {
            seek(to: 0)
            return
        }
        currentIndex -= 1
        loadAndPlay(record: queue[currentIndex], dataStore: dataStore)
    }

    func stop() {
        stopInternal(clearQueue: true)
    }

    private func stopInternal(clearQueue: Bool) {
        progressTimer?.invalidate()
        progressTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        if let tempURL = tempDecryptedURL {
            try? FileManager.default.removeItem(at: tempURL)
            tempDecryptedURL = nil
        }
        if clearQueue {
            currentRecord = nil
            queue = []
            currentIndex = 0
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    // MARK: - Cắt và lưu đoạn âm thanh (Audio Trimmer)

    func trimAndSave(
        record: CallRecord,
        startTime: TimeInterval,
        endTime: TimeInterval,
        newContactTitle: String?,
        dataStore: DataStore
    ) async throws -> CallRecord {
        let sourceURL = dataStore.audioURL(for: record)
        var tempDecrypted: URL? = nil
        let inputURL: URL

        if record.isEncrypted {
            let dec = try SecurityService.shared.decryptFileToTemporaryURL(at: sourceURL, fileExtension: record.audioFormat)
            tempDecrypted = dec
            inputURL = dec
        } else {
            inputURL = sourceURL
        }
        defer {
            if let tempDecrypted { try? FileManager.default.removeItem(at: tempDecrypted) }
        }

        let asset = AVURLAsset(url: inputURL)
        let titleName = (newContactTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? newContactTitle!
            : "\(record.displayTitle)_Cat"

        let outFileName = dataStore.uniqueAudioFileName(
            date: Date(),
            contactName: titleName,
            source: record.callSource,
            fileExtension: "m4a"
        )
        let outURL = dataStore.recordingsDirectory.appendingPathComponent(outFileName)

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "AudioPlayerService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không thể khởi tạo bộ cắt âm thanh."])
        }

        let startCM = CMTime(seconds: max(0, startTime), preferredTimescale: 600)
        let endCM = CMTime(seconds: max(startTime + 0.5, endTime), preferredTimescale: 600)
        exportSession.outputURL = outURL
        exportSession.outputFileType = .m4a
        exportSession.timeRange = CMTimeRange(start: startCM, end: endCM)

        await exportSession.export()

        if exportSession.status != .completed {
            throw exportSession.error ?? NSError(domain: "AudioPlayerService", code: -2, userInfo: [NSLocalizedDescriptionKey: "Cắt đoạn âm thanh thất bại."])
        }

        var isEncrypted = false
        if dataStore.settings.encryptSensitiveFiles {
            try? SecurityService.shared.encryptFile(at: outURL)
            isEncrypted = true
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: outURL.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        let trimmedDuration = max(0, endTime - startTime)

        let newRecord = CallRecord(
            contactId: record.contactId,
            contactName: titleName,
            phoneNumber: record.phoneNumber,
            zaloName: record.zaloName,
            facebookName: record.facebookName,
            callSource: record.callSource,
            captureMethod: record.captureMethod,
            startTime: Date(),
            endTime: Date().addingTimeInterval(trimmedDuration),
            duration: trimmedDuration,
            notes: "Cắt từ bản ghi: \(record.displayTitle)",
            tags: record.tags + ["Đoạn cắt"],
            audioFileName: outFileName,
            fileSizeBytes: size,
            audioFormat: "m4a",
            sampleRate: record.sampleRate,
            bitRate: record.bitRate,
            isEncrypted: isEncrypted
        )

        dataStore.addRecord(newRecord)
        return newRecord
    }

    // MARK: - Trích xuất sóng âm thật từ tệp âm thanh

    func extractWaveform(from url: URL, targetBarCount: Int = 64) {
        Task.detached(priority: .utility) {
            let samples = Self.computeWaveformSamples(url: url, count: targetBarCount)
            await MainActor.run {
                self.waveformSamples = samples
            }
        }
    }

    nonisolated private static func computeWaveformSamples(url: URL, count: Int) -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return Array(repeating: 0.25, count: count)
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        reader.add(output)
        guard reader.startReading() else {
            return Array(repeating: 0.25, count: count)
        }

        var allBuckets: [Float] = []
        while let sampleBuffer = output.copyNextSampleBuffer(),
              let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
            var length = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
            if let dataPointer, length > 0 {
                let sampleCount = length / MemoryLayout<Int16>.size
                let int16Ptr = UnsafeRawPointer(dataPointer).bindMemory(to: Int16.self, capacity: sampleCount)
                var sum: Float = 0
                let step = max(1, sampleCount / 16)
                var taken = 0
                for i in stride(from: 0, to: sampleCount, by: step) {
                    sum += abs(Float(int16Ptr[i])) / Float(Int16.max)
                    taken += 1
                }
                if taken > 0 {
                    allBuckets.append(sum / Float(taken))
                }
            }
        }

        guard !allBuckets.isEmpty else {
            return Array(repeating: 0.25, count: count)
        }

        var result: [Float] = []
        let chunkSize = max(1, allBuckets.count / count)
        for i in 0..<count {
            let start = min(i * chunkSize, allBuckets.count - 1)
            let end = min(start + chunkSize, allBuckets.count)
            let slice = allBuckets[start..<end]
            let avg = slice.reduce(0, +) / Float(max(1, slice.count))
            result.append(max(0.08, min(1.0, avg * 2.8)))
        }
        return result
    }

    // MARK: - Màn hình khóa & Tiến trình

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
            }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: 15) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: -15) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let record = currentRecord else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: DataStore.shared.settings.hidePreviewContent ? "Bản ghi riêng tư" : record.displayTitle,
            MPMediaItemPropertyArtist: "Call Recorder Pro • \(record.callSource.displayName)",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension AudioPlayerService: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.playNext(dataStore: DataStore.shared)
        }
    }
}
