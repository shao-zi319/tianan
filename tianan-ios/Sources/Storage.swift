import Foundation
import CryptoKit
import Security

struct Storage {
    let scope: String

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Tianan") + "." + scope,
         kSecAttrAccount as String: key]
    }

    func read(_ key: String) -> String {
        var request = query(key)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func save(_ key: String, _ value: String) -> Bool {
        let request = query(key)
        if value.isEmpty {
            let status = SecItemDelete(request as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attrs: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(request as CFDictionary, attrs as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        return SecItemAdd(request.merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    private func file(_ name: String) throws -> URL {
        let manager = FileManager.default
        let root = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                   appropriateFor: nil, create: true)
        var directory = root.appendingPathComponent(scope, isDirectory: true)
        if !manager.fileExists(atPath: directory.path) {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        return directory.appendingPathComponent(Self.hash(Data(name.utf8)))
    }

    // Only the bundled main frame can call this synchronous, local-only API.
    func perform(_ command: String, _ key: String, _ value: String) -> String? {
        do {
            switch command {
            case "hash": return Self.hash(Data(key.utf8))
            case "hashImage":
                guard let data = Data(base64Encoded: key) else { return nil }
                return Self.hash(data)
            case "read": return read(key)
            case "save": return save(key, value) ? "1" : nil
            case "loadStudy": return (try? String(contentsOf: file(key), encoding: .utf8)) ?? ""
            case "saveStudy":
                try Data(value.utf8).write(to: file(key), options: [.atomic, .completeFileProtection])
                return "1"
            case "deleteImage":
                guard key.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else { return nil }
                try FileManager.default.removeItem(at: file("image_" + key))
                return "1"
            default: return nil
            }
        } catch { return nil }
    }
}
