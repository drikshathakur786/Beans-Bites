//
//  KeychainStore.swift
//  Beans&Bites
//
//  Stores Supabase session tokens securely in the iOS Keychain so auth state
//  is protected on-device and isolated from plain JSON files.
//

import Foundation
import Security

struct CloudSessionTokens: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let userID: UUID
    let email: String
    let expiresAt: Date

    var isExpiredOrExpiringSoon: Bool {
        Date().addingTimeInterval(60) >= expiresAt
    }
}

enum KeychainStore {
    private static let service = "com.drikshathakur.BeansBites.supabase"
    private static let sessionAccount = "supabase.session.v1"

    static func saveSession(_ tokens: CloudSessionTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount
        ]

        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func loadSession() -> CloudSessionTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(CloudSessionTokens.self, from: data)
    }

    static func clearSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}
