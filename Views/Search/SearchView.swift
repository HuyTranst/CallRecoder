import SwiftUI

struct SearchView: View {
    @EnvironmentObject var dataStore: DataStore
    @ObservedObject var player = AudioPlayerService.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var filter = SearchFilter()
    @State private var showAdvancedFilters = false

    var onOpenRecord: (CallRecord) -> Void

    private var results: [CallRecord] {
        VietnameseTextNormalizer.searchRecords(
            dataStore.records,
            filter: filter,
            contacts: dataStore.contacts
        )
    }

    private var suggestions: [String] {
        VietnameseTextNormalizer.suggestions(
            for: filter.query,
            records: dataStore.records,
            contacts: dataStore.contacts
        )
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Thanh tìm kiếm thông minh
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("Tìm tên không dấu, SĐT, Zalo, nội dung...", text: $filter.query)
                                .autocorrectionDisabled()
                            if !filter.query.isEmpty {
                                Button {
                                    filter.query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding(10)
                        .background(AppTheme.cardBackground(for: colorScheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
                        )

                        Button {
                            showAdvancedFilters = true
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.title3)
                                    .foregroundColor(.white)
                                    .frame(width: 42, height: 42)
                                    .background(AppTheme.primaryBlue)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                if filter.activeFilterCount > 0 {
                                    Text("\(filter.activeFilterCount)")
                                        .font(.caption2.bold())
                                        .foregroundColor(.white)
                                        .padding(4)
                                        .background(AppTheme.accentTeal)
                                        .clipShape(Circle())
                                        .offset(x: 5, y: -5)
                                }
                            }
                        }
                    }

                    // Gợi ý khi đang nhập
                    if !suggestions.isEmpty && !filter.query.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestions, id: \.self) { item in
                                    Button {
                                        filter.query = item
                                    } label: {
                                        Text(item)
                                            .font(.caption)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(AppTheme.accentTeal.opacity(0.14))
                                            .foregroundColor(AppTheme.accentTeal)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    // Thanh bộ lọc nhanh
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            quickFilterChip(title: "Yêu thích", isActive: filter.onlyFavorites) {
                                filter.onlyFavorites.toggle()
                            }
                            quickFilterChip(title: "Có ghi chú", isActive: filter.onlyWithNotes) {
                                filter.onlyWithNotes.toggle()
                            }
                            quickFilterChip(title: "Có văn bản AI", isActive: filter.onlyWithTranscript) {
                                filter.onlyWithTranscript.toggle()
                            }
                            if !filter.isDefault {
                                Button("Xóa lọc") {
                                    filter = SearchFilter()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundColor(AppTheme.dangerRed)
                                .padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .padding()

                // Kết quả tìm kiếm
                if results.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass.circle")
                            .font(.system(size: 44))
                            .foregroundColor(.secondary)
                        Text("Không tìm thấy bản ghi phù hợp")
                            .font(.headline)
                        Text("Hỗ trợ tìm không dấu (vd: \"nguyen van a\"), SĐT bỏ qua dấu cách/gạch ngang, hoặc câu nói trong bản chép lời.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            HStack {
                                Text("Tìm thấy \(results.count) kết quả")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                                Spacer()
                            }
                            ForEach(results) { record in
                                RecordRowCard(
                                    record: record,
                                    hidePreview: dataStore.settings.hidePreviewContent,
                                    onPlayTap: {
                                        player.play(record: record, inQueue: results, dataStore: dataStore)
                                    }
                                )
                                .onTapGesture {
                                    onOpenRecord(record)
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 20)
                    }
                }
            }
            .background(AppTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Tìm kiếm thông minh")
            .sheet(isPresented: $showAdvancedFilters) {
                AdvancedFilterSheet(filter: $filter)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func quickFilterChip(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isActive ? AppTheme.primaryBlue : AppTheme.primaryBlue.opacity(0.1))
                .foregroundColor(isActive ? .white : AppTheme.primaryBlue)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Bộ lọc nâng cao kết hợp nhiều điều kiện

struct AdvancedFilterSheet: View {
    @Binding var filter: SearchFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("Khoảng ngày (Từ ngày - Đến ngày)") {
                    Toggle("Lọc theo khoảng ngày", isOn: $filter.useDateRange)
                    if filter.useDateRange {
                        DatePicker("Từ ngày", selection: $filter.dateFrom, displayedComponents: .date)
                        DatePicker("Đến ngày", selection: $filter.dateTo, displayedComponents: .date)
                    }
                }

                Section("Chọn riêng Ngày / Tháng / Năm") {
                    Picker("Ngày", selection: $filter.specificDay) {
                        Text("Tất cả").tag(Int?.none)
                        ForEach(1...31, id: \.self) { d in Text("Ngày \(d)").tag(Int?.some(d)) }
                    }
                    Picker("Tháng", selection: $filter.specificMonth) {
                        Text("Tất cả").tag(Int?.none)
                        ForEach(1...12, id: \.self) { m in Text("Tháng \(m)").tag(Int?.some(m)) }
                    }
                    Picker("Năm", selection: $filter.specificYear) {
                        Text("Tất cả").tag(Int?.none)
                        ForEach(2023...2028, id: \.self) { y in Text("Năm \(y)").tag(Int?.some(y)) }
                    }
                }

                Section("Giờ bắt đầu & Thời lượng") {
                    Toggle("Lọc theo giờ bắt đầu", isOn: $filter.useStartHourFilter)
                    if filter.useStartHourFilter {
                        Stepper("Từ \(filter.startHourFrom):00", value: $filter.startHourFrom, in: 0...23)
                        Stepper("Đến \(filter.startHourTo):59", value: $filter.startHourTo, in: 0...23)
                    }

                    Picker("Thời lượng", selection: $filter.durationOption) {
                        ForEach(DurationFilterOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                }

                Section("Nguồn cuộc gọi") {
                    ForEach(CallSource.allCases) { src in
                        Toggle(src.displayName, isOn: Binding(
                            get: { filter.selectedSources.contains(src) },
                            set: { on in
                                if on { filter.selectedSources.insert(src) }
                                else { filter.selectedSources.remove(src) }
                            }
                        ))
                    }
                }

                Section("Liên hệ & Thuộc tính") {
                    TextField("Lọc theo tên liên hệ", text: $filter.contactNameFilter)
                    TextField("Lọc theo số điện thoại", text: $filter.phoneFilter)
                        .keyboardType(.phonePad)
                    Toggle("Chỉ bản ghi có ghi chú", isOn: $filter.onlyWithNotes)
                    Toggle("Chỉ bản ghi yêu thích", isOn: $filter.onlyFavorites)
                    Toggle("Chỉ bản ghi có văn bản AI", isOn: $filter.onlyWithTranscript)
                }

                Section {
                    Button("Đặt lại tất cả bộ lọc", role: .destructive) {
                        filter = SearchFilter()
                    }
                }
            }
            .navigationTitle("Bộ lọc nâng cao")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Áp dụng") { dismiss() }
                        .font(.headline)
                }
            }
        }
    }
}
