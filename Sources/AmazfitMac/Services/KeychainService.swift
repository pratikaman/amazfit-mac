import Foundation
import Security

enum KeychainService {
    private static let service = "com.pratikaman.amazfit-mac"
    private static let account = "ble-auth-key"

    static func validate(rawInput: String) -> AuthKeyValidationResult {
        let stripped = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")

        guard !stripped.isEmpty else {
            return AuthKeyValidationResult(isValid: false, normalizedHex: "", message: "Enter your 32-character hex auth key.")
        }
        let hexAllowed = CharacterSet(charactersIn: "0123456789abcdef")
        guard stripped.unicodeScalars.allSatisfy({ hexAllowed.contains($0) }) else {
            return AuthKeyValidationResult(isValid: false, normalizedHex: stripped, message: "Key must contain only hex characters (0–9, a–f).")
        }
        guard stripped.count == 32 else {
            return AuthKeyValidationResult(isValid: false, normalizedHex: stripped, message: "Expected 32 hex characters (16 bytes), got \(stripped.count).")
        }
        return AuthKeyValidationResult(isValid: true, normalizedHex: stripped, message: "Valid 128-bit AES auth key.")
    }

    static func saveAuthKey(_ rawInput: String) -> Result<String, Error> {
        let check = validate(rawInput: rawInput)
        guard check.isValid else {
            return .failure(NSError(domain: service, code: 1, userInfo: [NSLocalizedDescriptionKey: check.message]))
        }
        guard let data = check.normalizedHex.data(using: .utf8) else {
            return .failure(NSError(domain: service, code: 2, userInfo: [NSLocalizedDescriptionKey: "UTF-8 encoding failed"]))
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            return .failure(NSError(domain: service, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (OSStatus \(status))."]))
        }
        return .success(check.normalizedHex)
    }

    static func loadAuthKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let hex = String(data: data, encoding: .utf8),
              validate(rawInput: hex).isValid else {
            return nil
        }
        return hex
    }

    static func deleteAuthKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func importKeyFromConfigFile() -> String? {
        let url = URL(fileURLWithPath: BLEConstants.authKeyFilePath)
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let check = validate(rawInput: content)
        return check.isValid ? check.normalizedHex : nil
    }
}
