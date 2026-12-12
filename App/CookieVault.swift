import Foundation
import Security

/// Tar vare på X-innloggingen (informasjonskapslene) i iPhonens nøkkelring,
/// så du forblir innlogget selv om appen installeres på nytt.
enum CookieVault {
    private static let service = "xstopp.cookies"
    private static let account = "x.com"

    static func isXDomain(_ domain: String) -> Bool {
        let d = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return d == "x.com" || d.hasSuffix(".x.com") || d == "twitter.com" || d.hasSuffix(".twitter.com")
    }

    static func hasLogin(_ cookies: [HTTPCookie]) -> Bool {
        cookies.contains { $0.name == "auth_token" && isXDomain($0.domain) }
    }

    // MARK: - Lagre / hente

    static func save(_ cookies: [HTTPCookie]) {
        let list: [[String: String]] = cookies.filter { isXDomain($0.domain) }.map { c in
            var d: [String: String] = [
                "name": c.name,
                "value": c.value,
                "domain": c.domain,
                "path": c.path,
                "secure": c.isSecure ? "1" : "0",
                "httpOnly": c.isHTTPOnly ? "1" : "0",
            ]
            if let expires = c.expiresDate {
                d["expires"] = String(expires.timeIntervalSince1970)
            }
            if let policy = c.sameSitePolicy {
                d["sameSite"] = policy.rawValue
            }
            return d
        }
        guard let data = try? JSONEncoder().encode(list) else { return }
        write(data)
    }

    static func load() -> [HTTPCookie] {
        guard let data = read(),
              let list = try? JSONDecoder().decode([[String: String]].self, from: data) else { return [] }
        let now = Date()
        return list.compactMap { d in
            guard let name = d["name"], let value = d["value"], let domain = d["domain"] else { return nil }
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: value,
                .domain: domain,
                .path: d["path"] ?? "/",
            ]
            if d["secure"] == "1" { props[.secure] = "TRUE" }
            if d["httpOnly"] == "1" { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let raw = d["expires"], let seconds = Double(raw) {
                let expires = Date(timeIntervalSince1970: seconds)
                if expires < now { return nil } // utløpt
                props[.expires] = expires
            }
            if let sameSite = d["sameSite"] {
                props[.sameSitePolicy] = sameSite
            }
            return HTTPCookie(properties: props)
        }
    }

    // MARK: - Nøkkelring

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func write(_ data: Data) {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery
            add.merge(attributes) { _, new in new }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    private static func read() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
