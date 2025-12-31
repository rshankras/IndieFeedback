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

    private func save(key: String, value: String) {
        let data = value.data(using: .utf8)!

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data
        ]

        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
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
