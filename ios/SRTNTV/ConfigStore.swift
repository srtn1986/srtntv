// Ayarlar: genel bilgiler uygulama klasorunde JSON, sifre Anahtar Zinciri'nde (Keychain).
import Foundation
import Security

protocol ConfigStore: Sendable {
    func load() -> [String: Any]
    func save(_ cfg: [String: Any])
}

struct DeviceConfigStore: ConfigStore {
    private var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "SRTN TV", kSecAttrAccount: "xtream"]
    }

    func load() -> [String: Any] {
        var cfg = (try? Data(contentsOf: file))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        var q = query
        q[kSecReturnData] = true
        var out: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
            cfg["password"] = String(decoding: d, as: UTF8.self)
        }
        return cfg
    }

    func save(_ cfg: [String: Any]) {
        var c = cfg
        let pw = c.removeValue(forKey: "password") as? String ?? ""
        if let d = try? JSONSerialization.data(withJSONObject: c, options: .prettyPrinted) {
            try? d.write(to: file, options: .atomic)
        }
        if pw.isEmpty {
            SecItemDelete(query as CFDictionary)
            return
        }
        let value: [CFString: Any] = [kSecValueData: Data(pw.utf8),
                                      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, value as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil)
        }
    }
}
