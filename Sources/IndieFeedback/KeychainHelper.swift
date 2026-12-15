//
//  KeychainHelper.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 14/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import Foundation
import Security

class KeychainHelper {
    static let shared = KeychainHelper()

    private init() {}

    /// Returns a persistent device UUID, creating one if needed.
    /// The UUID is stored in Keychain and survives app reinstalls.
    func getOrCreateDeviceUUID() -> String {
        let key = FeedbackConfiguration.shared.deviceUUIDKey

        // Try to read from Keychain
        if let uuid = read(key: key) {
            return uuid
        }

        // Create new UUID and save
        let newUUID = UUID().uuidString
        save(key: key, value: newUUID)
        return newUUID
    }

    /// Adds the value, or updates it if the key exists. Nothing is deleted
    /// first, so a failed write never loses the stored ID.
    private func save(key: String, value: String) {
        let data = Data(value.utf8)
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        var add = match
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        if SecItemAdd(add as CFDictionary, nil) == errSecDuplicateItem {
            SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
    }

    private func read(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }

        return string
    }
}
