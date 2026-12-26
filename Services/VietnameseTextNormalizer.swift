import Foundation

/// Công cụ chuẩn hóa và tìm kiếm thông minh tiếng Việt không dấu, số điện thoại và lọc nâng cao
enum VietnameseTextNormalizer {

    /// Bỏ dấu tiếng Việt và chuyển về chữ thường (hỗ trợ đ/Đ -> d)
    static func normalize(_ input: String) -> String {
        let replaced = input
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
        let folded = replaced.folding(
            options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
            locale: Locale(identifier: "vi_VN")
        )
        return folded
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Chuẩn hóa số điện thoại: bỏ khoảng trắng, dấu chấm, dấu gạch ngang, ngoặc đơn, dấu +
    static func normalizePhone(_ phone: String) -> String {
        let digitsOnly = phone.filter { $0.isNumber }
        if digitsOnly.hasPrefix("84") && digitsOnly.count >= 10 {
            return "0" + digitsOnly.dropFirst(2)
        }
        return digitsOnly
    }

    /// Tạo tên file chuẩn theo cấu trúc: YYYY-MM-DD_HH-MM_TenLienHe_NguonGoi.m4a
    static func buildRecordingFileName(
        date: Date,
        contactName: String,
        source: CallSource,
        fileExtension: String = "m4a"
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let datePart = formatter.string(from: date)

        let rawContact = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedContact = normalize(rawContact.isEmpty ? "KhongRo" : rawContact)
        let safeContact = normalizedContact
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined()
        let contactSlug = safeContact.isEmpty ? "KhongRo" : String(safeContact.prefix(32))

        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return "\(datePart)_\(contactSlug)_\(source.fileSlug).\(ext.isEmpty ? "m4a" : ext)"
    }

    /// Khoảng cách Levenshtein cho tìm kiếm gần đúng
    static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var dp = Array(0...b.count)
        for i in 1...a.count {
            var prev = dp[0]
            dp[0] = i
            for j in 1...b.count {
                let temp = dp[j]
                if a[i - 1] == b[j - 1] {
                    dp[j] = prev
                } else {
                    dp[j] = min(prev, dp[j - 1], dp[j]) + 1
                }
                prev = temp
            }
        }
        return dp[b.count]
    }

    /// Kiểm tra từ khóa có khớp chính xác hoặc gần đúng với văn bản hay không
    static func fuzzyContains(haystack: String, query: String) -> Bool {
        let normHaystack = normalize(haystack)
        let normQuery = normalize(query)
        guard !normQuery.isEmpty else { return true }
        if normHaystack.contains(normQuery) { return true }

        let queryTokens = normQuery.split(separator: " ").map(String.init)
        let haystackTokens = normHaystack.split(separator: " ").map(String.init)

        // Mọi token trong query đều phải khớp trực tiếp hoặc gần đúng với ít nhất 1 token trong haystack
        return queryTokens.allSatisfy { qToken in
            if normHaystack.contains(qToken) { return true }
            guard qToken.count >= 3 else { return false }
            let maxAllowedErrors = qToken.count >= 6 ? 2 : 1
            return haystackTokens.contains { hToken in
                abs(hToken.count - qToken.count) <= maxAllowedErrors &&
                levenshteinDistance(hToken, qToken) <= maxAllowedErrors
            }
        }
    }

    /// Lọc và xếp hạng kết quả tìm kiếm bản ghi
    static func searchRecords(_ records: [CallRecord], filter: SearchFilter, contacts: [ContactItem] = []) -> [CallRecord] {
        let activeRecords = records.filter { !$0.isDeleted }
        let calendar = Calendar.current

        // Xử lý từ khóa thời gian tự nhiên (hôm nay, hôm qua)
        let normQuery = normalize(filter.query)
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)

        let filtered = activeRecords.filter { record in
            // 1. Lọc từ khóa tổng hợp (tên, SĐT, Zalo, Facebook, ghi chú, nhãn, ngày/tháng/năm/giờ, transcript, tóm tắt)
            if !normQuery.isEmpty {
                let phoneQuery = normalizePhone(filter.query)
                let phoneMatched = !phoneQuery.isEmpty && normalizePhone(record.phoneNumber).contains(phoneQuery)

                let dateFormatter = DateFormatter()
                dateFormatter.locale = Locale(identifier: "vi_VN")
                dateFormatter.dateFormat = "dd/MM/yyyy HH:mm yyyy-MM-dd"
                let dateString = dateFormatter.string(from: record.startTime)

                var timeHint = ""
                if calendar.isDate(record.startTime, inSameDayAs: today) {
                    timeHint = "hom nay"
                } else if let yesterday, calendar.isDate(record.startTime, inSameDayAs: yesterday) {
                    timeHint = "hom qua"
                }

                // Bổ sung thông tin liên hệ từ danh bạ nếu có
                let linkedContact = contacts.first { $0.id == record.contactId }
                let linkedPhones = linkedContact?.phoneNumbers.joined(separator: " ") ?? ""

                let searchableBlob = [
                    record.contactName,
                    record.phoneNumber,
                    linkedPhones,
                    record.zaloName,
                    record.facebookName,
                    record.callSource.displayName,
                    record.notes,
                    record.tags.joined(separator: " "),
                    record.transcript,
                    record.summary,
                    record.detectedTopics.joined(separator: " "),
                    record.bookmarks.map { "\($0.title) \($0.note)" }.joined(separator: " "),
                    dateString,
                    timeHint
                ].joined(separator: " ")

                let textMatched = fuzzyContains(haystack: searchableBlob, query: filter.query)
                if !phoneMatched && !textMatched {
                    return false
                }
            }

            // 2. Khoảng ngày từ - đến
            if filter.useDateRange {
                let startOfDay = calendar.startOfDay(for: filter.dateFrom)
                let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: filter.dateTo)) ?? filter.dateTo
                if record.startTime < startOfDay || record.startTime >= endOfDay {
                    return false
                }
            }

            // 3. Chọn riêng ngày / tháng / năm
            if let day = filter.specificDay, record.day != day { return false }
            if let month = filter.specificMonth, record.month != month { return false }
            if let year = filter.specificYear, record.year != year { return false }

            // 4. Giờ bắt đầu
            if filter.useStartHourFilter {
                let hour = calendar.component(.hour, from: record.startTime)
                if filter.startHourFrom <= filter.startHourTo {
                    if hour < filter.startHourFrom || hour > filter.startHourTo { return false }
                } else {
                    if hour < filter.startHourFrom && hour > filter.startHourTo { return false }
                }
            }

            // 5. Thời lượng
            switch filter.durationOption {
            case .all: break
            case .under1Min: if record.duration >= 60 { return false }
            case .oneToFiveMin: if record.duration < 60 || record.duration > 300 { return false }
            case .over5Min: if record.duration <= 300 { return false }
            }

            // 6. Nguồn cuộc gọi
            if !filter.selectedSources.isEmpty && !filter.selectedSources.contains(record.callSource) {
                return false
            }

            // 7. Tên liên hệ riêng
            if !filter.contactNameFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                if !fuzzyContains(haystack: record.contactName, query: filter.contactNameFilter) {
                    return false
                }
            }

            // 8. Số điện thoại riêng
            if !filter.phoneFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                let targetPhone = normalizePhone(filter.phoneFilter)
                let recordPhone = normalizePhone(record.phoneNumber)
                if targetPhone.isEmpty || !recordPhone.contains(targetPhone) {
                    return false
                }
            }

            // 9. Có ghi chú / Yêu thích / Có bản chép lời
            if filter.onlyWithNotes && record.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
            if filter.onlyFavorites && !record.isFavorite {
                return false
            }
            if filter.onlyWithTranscript && record.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }

            return true
        }

        return filtered.sorted { $0.startTime > $1.startTime }
    }

    /// Gợi ý kết quả khi đang nhập từ khóa
    static func suggestions(for query: String, records: [CallRecord], contacts: [ContactItem], limit: Int = 8) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var candidates: [String] = []
        for contact in contacts {
            candidates.append(contact.fullName)
            candidates.append(contentsOf: contact.phoneNumbers)
            if !contact.zaloName.isEmpty { candidates.append(contact.zaloName) }
            if !contact.facebookName.isEmpty { candidates.append(contact.facebookName) }
        }
        for record in records where !record.isDeleted {
            if !record.contactName.isEmpty { candidates.append(record.contactName) }
            if !record.phoneNumber.isEmpty { candidates.append(record.phoneNumber) }
            candidates.append(contentsOf: record.tags)
            candidates.append(contentsOf: record.detectedTopics)
        }

        var seen = Set<String>()
        var results: [String] = []
        let phoneQuery = normalizePhone(trimmed)

        for item in candidates {
            let clean = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let key = normalize(clean)
            guard !seen.contains(key) else { continue }

            let matchesText = fuzzyContains(haystack: clean, query: trimmed)
            let matchesPhone = !phoneQuery.isEmpty && normalizePhone(clean).contains(phoneQuery)

            if matchesText || matchesPhone {
                seen.insert(key)
                results.append(clean)
                if results.count >= limit { break }
            }
        }
        return results
    }
}
