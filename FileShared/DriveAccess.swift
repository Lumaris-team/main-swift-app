import Foundation
import Security
import CryptoKit

/// Only a scoped, revocable grant crosses the process boundary.
struct DriveAccess: Codable {
    static let group = "group.com.danielersen.lumaris"
    let base: URL
    let grant: String
    let expires: Date
    var domain: String { Self.domain(for:base) }

    static func domain(for base:URL) -> String { "lumaris-" + identifier(base.absoluteString) }

    static func directory(_ domain:String) -> URL? {
        guard domain.hasPrefix("lumaris-"), domain.count == 72, domain.dropFirst(8).allSatisfy({ $0.isHexDigit }) else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?
            .appendingPathComponent("Library/Application Support/"+domain,isDirectory:true)
    }

    static func identifier(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func segment(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))) ?? ""
    }

    private static var key: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrAccessGroup as String:group,
         kSecAttrService as String:"com.danielersen.lumaris.files",
         kSecAttrAccount as String:"active"]
    }
    static func read() -> Self? {
        var query = key
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    func save() throws {
        let values: [String:Any] = [
            kSecValueData as String:try JSONEncoder().encode(self),
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(Self.key as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.key.merging(values) { _, v in v } as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
    }
    static func clear() { SecItemDelete(key as CFDictionary) }
}

/// ÉcoleDirecte session kept in the shared device Keychain only. It is scoped
/// to the current Lumaris account domain so a File Provider cannot reuse a
/// different account's ED session.
struct EDLocalSession: Codable {
    let accountDomain: String
    let studentID: Int
    var token: String
    var cookies: [String]
    var expires: Date

    private static let key: [String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrAccessGroup as String:DriveAccess.group,
        kSecAttrService as String:"com.danielersen.lumaris.ed-session",
        kSecAttrAccount as String:"active"
    ]

    static func read(for domain:String) -> Self? {
        var query = key
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data,
              let session = try? JSONDecoder().decode(Self.self,from:data),
              session.accountDomain == domain, session.expires > Date(), !session.token.isEmpty else { return nil }
        return session
    }

    func save() throws {
        let values: [String:Any] = [
            kSecValueData as String:try JSONEncoder().encode(self),
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(Self.key as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.key.merging(values) { _, value in value } as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
    }

    static func clear() { SecItemDelete(key as CFDictionary) }
}
