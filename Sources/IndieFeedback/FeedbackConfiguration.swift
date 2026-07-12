//
//  FeedbackConfiguration.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 31/12/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import Foundation

/// Configuration for the IndieFeedback system.
/// Customize these values for your app before using the feedback views.
///
/// Example usage:
/// ```swift
/// // In your App init or early in app lifecycle:
/// FeedbackConfiguration.shared.configure(
///     workerURL: "https://your-worker.workers.dev",
///     appName: "MyApp"
/// )
/// ```
public class FeedbackConfiguration {
    public static let shared = FeedbackConfiguration()

    // MARK: - Configuration Properties

    /// The URL of your Cloudflare Worker endpoint.
    /// Get this after deploying the IndieFeedback worker.
    public private(set) var workerURL: String = "https://indiefeedback.your-subdomain.workers.dev"

    /// Your app's name (used for Keychain storage key).
    /// This should be unique to your app to avoid conflicts.
    public private(set) var appName: String = "IndieFeedback"

    /// Bundle identifier prefix for Keychain storage.
    /// Defaults to your app's bundle identifier.
    public private(set) var keychainPrefix: String = Bundle.main.bundleIdentifier ?? "com.indiefeedback"

    /// App identifier for multi-tenant workers (sent as the `app` query parameter).
    /// Leave nil for single-app workers configured via REPO_OWNER/REPO_NAME.
    public private(set) var appID: String? = nil

    /// Shared secret sent as the `X-API-Secret` header.
    /// Set this if your worker has the API_SECRET secret configured.
    public private(set) var apiSecret: String? = nil

    // MARK: - Initialization

    private init() {}

    // MARK: - Configuration Methods

    /// Configure the feedback system with your custom settings.
    /// Call this once, early in your app's lifecycle (e.g., in App.init or AppDelegate).
    ///
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL (e.g., "https://myapp-feedback.workers.dev")
    ///   - appName: Your app's name for display and storage purposes
    ///   - appID: App identifier for multi-tenant workers (sent as `?app=`)
    ///   - apiSecret: Shared secret sent as the `X-API-Secret` header
    ///   - keychainPrefix: Optional custom prefix for Keychain storage (defaults to bundle ID)
    public func configure(
        workerURL: String,
        appName: String,
        appID: String? = nil,
        apiSecret: String? = nil,
        keychainPrefix: String? = nil
    ) {
        self.workerURL = workerURL
        self.appName = appName
        if let appID = appID {
            self.appID = appID
        }
        if let apiSecret = apiSecret {
            self.apiSecret = apiSecret
        }
        if let prefix = keychainPrefix {
            self.keychainPrefix = prefix
        }
    }

    /// Keychain key for storing the device UUID.
    var deviceUUIDKey: String {
        "\(keychainPrefix).deviceUUID"
    }
}
