import SwiftUI

enum LibrarySegment: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case byContact = "Theo liên hệ"
    case favorites = "Yêu thích"
    case trash = "Thùng rác"

    var id: String { rawValue }
}

struct LibraryView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var player = AudioPlayerService.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var segment: LibrarySegment = .all
    @State private var selectionMode = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var showContactsManager = false
    @State private var alertMessage: String?
    @State private var showAlert = false

    var onOpenRecord: (CallRecord) -> Void

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                Picker("Chế độ xem", selection: $segment) {
                    ForEach(LibrarySegment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if selectionMode && !selectedIDs.isEmpty {
                    bulkActionBar
                }

                ScrollView {
                    LazyVStack(spacing: 10) {
                        switch segment {
                        case .all:
                            recordsListView(dataStore.activeRecords)
                        case .byContact:
                            groupedByContactView
                        case .favorites:
                            recordsListView(dataStore.activeRecords.filter { $0.isFavorite })
                        case .trash:
                            trashListView
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .background(AppTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Thư viện")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showContactsManager = true
                    } label: {
                        Label("Danh bạ", systemImage: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if segment != .trash && segment != .byContact {
                        Button(selectionMode ? "Xong" : "Chọn") {
                            selectionMode.toggle()
                            if !selectionMode { selectedIDs.removeAll() }
                        }
                    } else if segment == .trash && !dataStore.trashedRecords.isEmpty {
                        Button("Dọn sạch", role: .destructive) {
                            dataStore.emptyTrash()
                        }
                        .foregroundColor(AppTheme.dangerRed)
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                ShareSheet(items: shareItems)
            }
            .sheet(isPresented: $showContactsManager) {
                ContactsManagerView(onOpenRecord: onOpenRecord)
            }
            .alert("Thông báo", isPresented: $showAlert) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private func recordsListView(_ list: [CallRecord]) -> some View {
        if list.isEmpty {
            emptyState(
                icon: "folder.badge.questionmark",
                title: "Không có bản ghi nào",
                subtitle: "Các bản ghi âm cuộc gọi hoặc tệp nhập ngoài sẽ xuất hiện tại đây."
            )
        } else {
            ForEach(list) { record in
                RecordRowCard(
                    record: record,
                    hidePreview: dataStore.settings.hidePreviewContent,
                    isSelected: selectedIDs.contains(record.id),
                    selectionMode: selectionMode,
                    onPlayTap: {
                        player.play(record: record, inQueue: list, dataStore: dataStore)
                    }
                )
                .onTapGesture {
                    if selectionMode {
                        if selectedIDs.contains(record.id) {
                            selectedIDs.remove(record.id)
                        } else {
                            selectedIDs.insert(record.id)
                        }
                    } else {
                        onOpenRecord(record)
                    }
                }
                .contextMenu {
                    Button {
                        dataStore.toggleFavorite(record)
                    } label: {
                        Label(record.isFavorite ? "Bỏ yêu thích" : "Yêu thích", systemImage: record.isFavorite ? "star.slash" : "star.fill")
                    }
                    Button {
                        exportSingleAudio(record)
                    } label: {
                        Label("Chia sẻ / Xuất M4A", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        dataStore.moveToTrash(record)
                    } label: {
                        Label("Chuyển vào thùng rác", systemImage: "trash")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var groupedByContactView: some View {
        let grouped = Dictionary(grouping: dataStore.activeRecords) { $0.displayTitle }
        let sortedKeys = grouped.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        if sortedKeys.isEmpty {
            emptyState(icon: "person.2", title: "Chưa có dữ liệu liên hệ", subtitle: "Hãy thêm liên hệ hoặc ghi âm cuộc gọi.")
        } else {
            ForEach(sortedKeys, id: \.self) { key in
                let items = grouped[key] ?? []
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "person.circle.fill")
                            .foregroundColor(AppTheme.primaryBlue)
                        Text(dataStore.settings.hidePreviewContent ? "Liên hệ riêng tư" : key)
                            .font(.headline)
                        Spacer()
                        Text("\(items.count) bản ghi")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 6)

                    ForEach(items) { rec in
                        RecordRowCard(
                            record: rec,
                            hidePreview: dataStore.settings.hidePreviewContent,
                            onPlayTap: {
                                player.play(record: rec, inQueue: items, dataStore: dataStore)
                            }
                        )
                        .onTapGesture {
                            onOpenRecord(rec)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var trashListView: some View {
        if dataStore.trashedRecords.isEmpty {
            emptyState(icon: "trash", title: "Thùng rác trống", subtitle: "Các bản ghi đã xóa sẽ được giữ tại đây trước khi xóa vĩnh viễn.")
        } else {
            ForEach(dataStore.trashedRecords) { record in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.displayTitle)
                            .font(.headline)
                        Text("\(record.callSource.displayName) • \(record.formattedDuration)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Khôi phục") {
                        dataStore.restoreFromTrash(record)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.accentTeal.opacity(0.15))
                    .foregroundColor(AppTheme.accentTeal)
                    .clipShape(Capsule())

                    Button(role: .destructive) {
                        dataStore.permanentlyDelete(record)
                    } label: {
                        Image(systemName: "trash.fill")
                            .foregroundColor(AppTheme.dangerRed)
                    }
                }
                .flatCard(cornerRadius: 14, padding: 12)
            }
        }
    }

    private var bulkActionBar: some View {
        HStack(spacing: 12) {
            Text("Đã chọn \(selectedIDs.count)")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Button {
                exportSelectedAudioFiles()
            } label: {
                Label("Xuất file", systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
            }
            Button {
                exportSelectedCSV()
            } label: {
                Label("CSV", systemImage: "tablecells")
                    .font(.caption.weight(.semibold))
            }
            Button(role: .destructive) {
                for id in selectedIDs {
                    if let rec = dataStore.records.first(where: { $0.id == id }) {
                        dataStore.moveToTrash(rec)
                    }
                }
                selectedIDs.removeAll()
                selectionMode = false
            } label: {
                Label("Xóa", systemImage: "trash")
                    .font(.caption.weight(.semibold))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.primaryBlue.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
    }

    private func exportSingleAudio(_ record: CallRecord) {
        do {
            let url = try BackupExportService.shared.prepareShareableAudioURL(for: record, dataStore: dataStore)
            shareItems = [url]
            showShareSheet = true
        } catch {
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func exportSelectedAudioFiles() {
        var urls: [URL] = []
        for id in selectedIDs {
            if let rec = dataStore.records.first(where: { $0.id == id }),
               let url = try? BackupExportService.shared.prepareShareableAudioURL(for: rec, dataStore: dataStore) {
                urls.append(url)
            }
        }
        if !urls.isEmpty {
            shareItems = urls
            showShareSheet = true
        }
    }

    private func exportSelectedCSV() {
        let selected = dataStore.records.filter { selectedIDs.contains($0.id) }
        do {
            let csvURL = try BackupExportService.shared.exportCSV(records: selected)
            shareItems = [csvURL]
            showShareSheet = true
        } catch {
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            Text(title).font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .flatCard(cornerRadius: 16, padding: 28)
        .padding(.top, 12)
    }
}
