import SwiftUI
import UIKit

struct ContactsManagerView: View {
    @EnvironmentObject var dataStore: DataStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var editingContact: ContactItem?
    @State private var showAddSheet = false

    var onOpenRecord: (CallRecord) -> Void

    private var filteredContacts: [ContactItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return dataStore.contacts }
        return dataStore.contacts.filter { c in
            let blob = "\(c.fullName) \(c.phoneNumbers.joined(separator: " ")) \(c.zaloName) \(c.facebookName)"
            return VietnameseTextNormalizer.fuzzyContains(haystack: blob, query: trimmed) ||
                c.phoneNumbers.contains { VietnameseTextNormalizer.normalizePhone($0).contains(VietnameseTextNormalizer.normalizePhone(trimmed)) }
        }
    }

    var body: some View {
        NavigationView {
            List {
                if filteredContacts.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.largeTitle)
                            .foregroundColor(AppTheme.primaryBlue)
                        Text("Chưa có liên hệ")
                            .font(.headline)
                        Text("Thêm liên hệ thủ công với nhiều số điện thoại, Zalo, Facebook và ảnh đại diện. Ứng dụng không tự ý truy cập danh bạ iPhone.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(filteredContacts) { contact in
                        NavigationLink {
                            ContactDetailHistoryView(contact: contact, onOpenRecord: onOpenRecord)
                        } label: {
                            HStack(spacing: 12) {
                                ContactAvatarView(contact: contact, size: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(contact.fullName)
                                        .font(.headline)
                                    if !contact.primaryPhone.isEmpty {
                                        Text(contact.primaryPhone)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    HStack(spacing: 8) {
                                        if !contact.zaloName.isEmpty {
                                            Text("Zalo: \(contact.zaloName)")
                                                .font(.caption2)
                                                .foregroundColor(AppTheme.vibrantBlue)
                                        }
                                        if !contact.facebookName.isEmpty {
                                            Text("FB: \(contact.facebookName)")
                                                .font(.caption2)
                                                .foregroundColor(AppTheme.accentTeal)
                                        }
                                    }
                                }
                                Spacer()
                                let count = dataStore.recordsForContact(contact).count
                                Text("\(count)")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(AppTheme.primaryBlue.opacity(0.12))
                                    .foregroundColor(AppTheme.primaryBlue)
                                    .clipShape(Capsule())
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                dataStore.deleteContact(contact)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                            Button {
                                editingContact = contact
                            } label: {
                                Label("Sửa", systemImage: "pencil")
                            }
                            .tint(AppTheme.primaryBlue)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Tìm liên hệ không dấu hoặc SĐT")
            .navigationTitle("Quản lý danh bạ")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                ContactEditorSheet(contact: nil) { saved in
                    dataStore.upsertContact(saved)
                }
            }
            .sheet(item: $editingContact) { contact in
                ContactEditorSheet(contact: contact) { saved in
                    dataStore.upsertContact(saved)
                }
            }
        }
    }
}

struct ContactAvatarView: View {
    @EnvironmentObject var dataStore: DataStore
    let contact: ContactItem
    var size: CGFloat = 44

    var body: some View {
        if let fileName = contact.avatarImageFileName,
           let uiImage = UIImage(contentsOfFile: dataStore.avatarsDirectory.appendingPathComponent(fileName).path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            ZStack {
                Circle()
                    .fill(AppTheme.primaryBlue.opacity(0.15))
                    .frame(width: size, height: size)
                Text(contact.initials)
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundColor(AppTheme.primaryBlue)
            }
        }
    }
}

struct ContactDetailHistoryView: View {
    @EnvironmentObject var dataStore: DataStore
    let contact: ContactItem
    var onOpenRecord: (CallRecord) -> Void

    var body: some View {
        let history = dataStore.recordsForContact(contact)
        List {
            Section("Thông tin liên hệ") {
                HStack(spacing: 14) {
                    ContactAvatarView(contact: contact, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(contact.fullName).font(.title3.bold())
                        if !contact.zaloName.isEmpty { Text("Zalo: \(contact.zaloName)").font(.caption) }
                        if !contact.facebookName.isEmpty { Text("Facebook: \(contact.facebookName)").font(.caption) }
                    }
                }
                ForEach(contact.phoneNumbers, id: \.self) { phone in
                    Label(phone, systemImage: "phone.fill")
                        .font(.subheadline)
                }
                if !contact.notes.isEmpty {
                    Text(contact.notes).font(.caption).foregroundColor(.secondary)
                }
            }

            Section("Lịch sử ghi âm (\(history.count))") {
                if history.isEmpty {
                    Text("Chưa có bản ghi nào gắn với liên hệ này.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(history) { rec in
                        Button {
                            onOpenRecord(rec)
                        } label: {
                            HStack {
                                Image(systemName: rec.callSource.iconName)
                                    .foregroundColor(rec.callSource.badgeColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rec.callSource.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text(rec.notes.isEmpty ? rec.audioFileName : rec.notes)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(rec.formattedDuration)
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(contact.fullName)
    }
}

struct ContactEditorSheet: View {
    @EnvironmentObject var dataStore: DataStore
    @Environment(\.dismiss) private var dismiss

    let contact: ContactItem?
    var onSave: (ContactItem) -> Void

    @State private var fullName = ""
    @State private var phoneNumbers: [String] = [""]
    @State private var zaloName = ""
    @State private var facebookName = ""
    @State private var notes = ""
    @State private var selectedImage: UIImage?
    @State private var showImagePicker = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Spacer()
                        Button {
                            showImagePicker = true
                        } label: {
                            VStack(spacing: 6) {
                                if let selectedImage {
                                    Image(uiImage: selectedImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 80, height: 80)
                                        .clipShape(Circle())
                                } else {
                                    Circle()
                                        .fill(AppTheme.primaryBlue.opacity(0.14))
                                        .frame(width: 80, height: 80)
                                        .overlay(
                                            Image(systemName: "camera.fill")
                                                .font(.title2)
                                                .foregroundColor(AppTheme.primaryBlue)
                                        )
                                }
                                Text("Chọn ảnh đại diện")
                                    .font(.caption)
                            }
                        }
                        Spacer()
                    }
                }

                Section("Thông tin cơ bản") {
                    TextField("Họ và tên", text: $fullName)
                    TextField("Tên tài khoản Zalo", text: $zaloName)
                    TextField("Tên tài khoản Facebook", text: $facebookName)
                }

                Section("Số điện thoại (Hỗ trợ nhiều số)") {
                    ForEach(phoneNumbers.indices, id: \.self) { idx in
                        HStack {
                            TextField("Số điện thoại \(idx + 1)", text: $phoneNumbers[idx])
                                .keyboardType(.phonePad)
                            if phoneNumbers.count > 1 {
                                Button(role: .destructive) {
                                    phoneNumbers.remove(at: idx)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                }
                            }
                        }
                    }
                    Button {
                        phoneNumbers.append("")
                    } label: {
                        Label("Thêm số điện thoại", systemImage: "plus.circle.fill")
                    }
                }

                Section("Ghi chú") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle(contact == nil ? "Thêm liên hệ" : "Sửa liên hệ")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Lưu") {
                        saveContact()
                    }
                    .disabled(fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .font(.headline)
                }
            }
            .sheet(isPresented: $showImagePicker) {
                PhotoLibraryPicker(image: $selectedImage)
            }
            .onAppear {
                if let contact {
                    fullName = contact.fullName
                    phoneNumbers = contact.phoneNumbers.isEmpty ? [""] : contact.phoneNumbers
                    zaloName = contact.zaloName
                    facebookName = contact.facebookName
                    notes = contact.notes
                    if let fileName = contact.avatarImageFileName {
                        selectedImage = UIImage(contentsOfFile: dataStore.avatarsDirectory.appendingPathComponent(fileName).path)
                    }
                }
            }
        }
    }

    private func saveContact() {
        var avatarFileName = contact?.avatarImageFileName
        if let selectedImage, let jpeg = selectedImage.jpegData(compressionQuality: 0.78) {
            let name = avatarFileName ?? "avatar_\(UUID().uuidString).jpg"
            let url = dataStore.avatarsDirectory.appendingPathComponent(name)
            try? jpeg.write(to: url, options: .atomic)
            avatarFileName = name
        }

        let cleanedPhones = phoneNumbers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let item = ContactItem(
            id: contact?.id ?? UUID(),
            fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            phoneNumbers: cleanedPhones,
            zaloName: zaloName.trimmingCharacters(in: .whitespacesAndNewlines),
            facebookName: facebookName.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes,
            avatarImageFileName: avatarFileName,
            createdAt: contact?.createdAt ?? Date(),
            updatedAt: Date()
        )
        onSave(item)
        dismiss()
    }
}

struct PhotoLibraryPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PhotoLibraryPicker
        init(parent: PhotoLibraryPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.image = img
            }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
