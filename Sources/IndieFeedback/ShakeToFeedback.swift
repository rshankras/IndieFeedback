//
//  ShakeToFeedback.swift
//  IndieFeedback
//
//  A view modifier that presents feedback when the user shakes their device.
//
//  Usage:
//  ```swift
//  ContentView()
//      .shakeToFeedback(workerURL: "https://your-worker.workers.dev")
//  ```
//

import SwiftUI

#if os(iOS)
import UIKit

// MARK: - Shake Detection

/// Extension to detect shake gestures on iOS
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

extension Notification.Name {
    static let deviceDidShake = Notification.Name("deviceDidShake")
}

// MARK: - Shake Gesture View Modifier

struct ShakeGestureViewModifier: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                action()
            }
    }
}

extension View {
    func onShake(perform action: @escaping () -> Void) -> some View {
        self.modifier(ShakeGestureViewModifier(action: action))
    }
}
#endif

// MARK: - Shake To Feedback Modifier

/// Shake (iOS) / ⌘⇧F (macOS) → posts the shared feedback-request
/// notification; presentation is handled by the included feedbackSheet
/// listener, so FeedbackCommands and other triggers share one sheet.
struct ShakeToFeedbackModifier: ViewModifier {
    let workerURL: String
    let appName: String?
    let appID: String?
    let apiSecret: String?

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onShake {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                FeedbackCenter.present()
            }
            .feedbackSheet(workerURL: workerURL, appID: appID, apiSecret: apiSecret)
        #elseif os(macOS)
        content
            .background(
                Button("") {
                    FeedbackCenter.present()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .hidden()
            )
            .feedbackSheet(workerURL: workerURL, appID: appID, apiSecret: apiSecret)
        #endif
    }
}

// MARK: - Public Extension

public extension View {
    /// Adds shake-to-feedback functionality to any view.
    ///
    /// On iOS, shaking the device will present the feedback form.
    /// On macOS, use Cmd+Shift+F keyboard shortcut.
    ///
    /// Example:
    /// ```swift
    /// ContentView()
    ///     .shakeToFeedback(workerURL: "https://your-worker.workers.dev")
    /// ```
    ///
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL
    ///   - appName: Optional app name for Keychain storage
    ///   - appID: App identifier for multi-tenant workers
    ///   - apiSecret: Shared secret, if your worker requires one
    /// - Returns: A view with shake-to-feedback enabled
    func shakeToFeedback(workerURL: String, appName: String? = nil, appID: String? = nil, apiSecret: String? = nil) -> some View {
        self.modifier(ShakeToFeedbackModifier(workerURL: workerURL, appName: appName, appID: appID, apiSecret: apiSecret))
    }
}
