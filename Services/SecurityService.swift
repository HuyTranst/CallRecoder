import Foundation
import LocalAuthentication
import CryptoKit
import Security

/// Quản lý bảo mật: Face ID, Mật khẩu dự phòng (SHA-256), Mã hóa file AES-GCM và Khóa ứng dụng
final class SecurityService: ObservableObject {
    static let shared = SecurityService()

    @Published var isLocked: Bool = false
    @Published var biometricErrorMessage: String?

    private let passcodeHashKey = "CallRecorderPro.PasscodeHash.v1"
    private let encryptionKeyTag = "com.callrecorderpro.aeskey.v1"
    private var cachedSymmetricKey: SymmetricKey?

    private init() {}

    var hasPasscode: Bool {
        UserDefaults.standard.string(forKey: passcodeHashKey) != nil
    }

    var biometricTypeName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Sinh trắc học"
        }
    }

    func shouldLockApp(settings: AppSettings) -> Bool {
        settings.enableFaceID || hasPasscode
    }

    func lockIfNeeded(settings: AppSettings) {
        if settings.autoLockOnBackground && shouldLockApp(settings: settings) {
            isLocked = true
        }
    }

    // MARK: - Mật khẩu dự phòng (PIN)

    func setPasscode(_ passcode: String) {
        let hash = sha256(passcode)
        UserDefaults.standard.set(hash, forKey: passcodeHashKey)
    }

    func removePasscode() {
        UserDefaults.standard.removeObject(forKey: passcodeHashKey)
    }

    func verifyPasscode(_ passcode: String) -> Bool {
        guard let savedHash = UserDefaults.standard.string(forKey: passcodeHashKey) else {
            return false
        }
        let valid = sha256(passcode) == savedHash
        if valid {
            DispatchQueue.main.async {
                self.isLocked = false
                self.biometricErrorMessage = nil
            }
        }
        return valid
    }

    private func sha256(_ input: String) -> String {
        let salted = "CRP_SALT_2026_" + input
        let digest = SHA256.hash(data: Data(salted.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Face ID / Touch ID

    func authenticateWithBiometrics(completion: ((Bool) -> Void)? = nil) {
        let context = LAContext()
        context.localizedFallbackTitle = "Dùng mật khẩu"
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Mở khóa Call Recorder Pro để truy cập bản ghi âm riêng tư"
            ) { success, authError in
                DispatchQueue.main.async {
                    if success {
                        self.isLocked = false
                        self.biometricErrorMessage = nil
                    } else {
                        self.biometricErrorMessage = authError?.localizedDescription ?? "Xác thực không thành công"
                    }
                    completion?(success)
                }
            }
        } else {
            DispatchQueue.main.async {
                self.biometricErrorMessage = error?.localizedDescription ?? "Thiết bị chưa bật Face ID / Touch ID"
                completion?(false)
            }
        }
    }

    // MARK: - Mã hóa file âm thanh nhạy cảm bằng AES-GCM (CryptoKit)

    func getOrCreateSymmetricKey() -> SymmetricKey {
        if let cachedSymmetricKey {
            return cachedSymmetricKey
        }
        if let storedData = loadKeyFromKeychain(), storedData.count == 32 {
            let key = SymmetricKey(data: storedData)
            cachedSymmetricKey = key
            return key
        }
        if let fallbackData = loadFallbackKeyData(), fallbackData.count == 32 {
            let key = SymmetricKey(data: fallbackData)
            cachedSymmetricKey = key
            return key
        }
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        saveKeyToKeychain(keyData)
        saveFallbackKeyData(keyData)
        cachedSymmetricKey = newKey
        return newKey
    }

    private var fallbackKeyURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CallRecorderProData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(".crp_key.bin")
    }

    private func saveFallbackKeyData(_ data: Data) {
        try? data.write(to: fallbackKeyURL, options: [.atomic, .completeFileProtection])
    }

    private func loadFallbackKeyData() -> Data? {
        try? Data(contentsOf: fallbackKeyURL)
    }

    func encryptData(_ data: Data) throws -> Data {
        let key = getOrCreateSymmetricKey()
        let sealedBox = try AES.GCM.seal(data, using: key)
        guard let combined = sealedBox.combined else {
            throw NSError(domain: "SecurityService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không thể đóng gói dữ liệu mã hóa"])
        }
        return combined
    }

    func decryptData(_ combinedData: Data) throws -> Data {
        let key = getOrCreateSymmetricKey()
        let sealedBox = try AES.GCM.SealedBox(combined: combinedData)
        return try AES.GCM.open(sealedBox, using: key)
    }

    func encryptFile(at url: URL) throws {
        let rawData = try Data(contentsOf: url)
        let encrypted = try encryptData(rawData)
        try encrypted.write(to: url, options: .atomic)
    }

    func decryptFileToTemporaryURL(at encryptedURL: URL, fileExtension: String) throws -> URL {
        let encryptedData = try Data(contentsOf: encryptedURL)
        let decryptedData = try decryptData(encryptedData)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dec_\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
        try decryptedData.write(to: tempURL, options: .atomic)
        return tempURL
    }

    private func saveKeyToKeychain(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: encryptionKeyTag,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    private func loadKeyFromKeychain() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: encryptionKeyTag,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }
}
