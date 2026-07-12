//
//  FeedbackEntryPoints.swift
//  IndieFeedback
//
//  Native placement helpers — meet users where they already look:
//  - FeedbackCenter.present()  — programmatic trigger from anywhere
//  - .feedbackSheet(...)       — the listener that presents the composer
//  - FeedbackCommands          — macOS Help menu item ("Send Feedback…")
//  - FeedbackSettingsRow       — ready-made row for iOS/macOS Settings
//

import SwiftUI

// MARK: - Programmatic Trigger

/// Central trigger for presenting the feedback composer.
///
/// Call `FeedbackCenter.present()` from anywhere (menu items, buttons,
/// onboarding tips). A `.feedbackSheet(...)` modifier — or
/// `.shakeToFeedback(...)`, which includes one — must be attached to a
/// visible view to do the presenting.
public enum FeedbackCenter {
    public static func present() {
        NotificationCenter.default.post(name: .indieFeedbackRequested, object: nil)
    }
}

extension Notification.Name {
    static let indieFeedbackRequested = Notification.Name("IndieFeedbackRequested")
}

// MARK: - Sheet Listener

struct FeedbackSheetModifier: ViewModifier {
    let workerURL: String
    let appID: String?
    let apiSecret: String?

    @State private var showingFeedback = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .indieFeedbackRequested)) { _ in
                showingFeedback = true
            }
            .sheet(isPresented: $showingFeedback) {
                #if os(macOS)
                AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL, appID: appID, apiSecret: apiSecret))
                    .frame(minWidth: 420, minHeight: 400)
                #else
                AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL, appID: appID, apiSecret: apiSecret))
                #endif
            }
    }
}

public extension View {
    /// Presents the feedback composer whenever `FeedbackCenter.present()`
    /// is called (e.g. from `FeedbackCommands` in the macOS Help menu).
    ///
    /// Attach once to your root view. Don't combine with
    /// `.shakeToFeedback(...)` on the same view — that modifier already
    /// includes this listener.
    func feedbackSheet(workerURL: String, appID: String? = nil, apiSecret: String? = nil) -> some View {
        self.modifier(FeedbackSheetModifier(workerURL: workerURL, appID: appID, apiSecret: apiSecret))
    }
}

// MARK: - macOS Help Menu Command

#if os(macOS)
/// Adds "Send Feedback…" to the Help menu — the place Mac users expect
/// it (every Apple app has one there).
///
/// Pair it with a `.feedbackSheet(...)` (or `.shakeToFeedback(...)`)
/// modifier on your root view:
/// ```swift
/// @main
/// struct MyApp: App {
///     var body: some Scene {
///         WindowGroup {
///             ContentView()
///                 .feedbackSheet(workerURL: "https://your-worker.workers.dev")
///         }
///         .commands {
///             FeedbackCommands()
///         }
///     }
/// }
/// ```
///
/// - Parameter shortcut: Optional keyboard shortcut for the menu item.
///   Leave nil if you also use `.shakeToFeedback`, which already
///   registers ⌘⇧F.
public struct FeedbackCommands: Commands {
    let title: String
    let shortcut: KeyboardShortcut?

    public init(title: String = "Send Feedback…", shortcut: KeyboardShortcut? = nil) {
        self.title = title
        self.shortcut = shortcut
    }

    public var body: some Commands {
        CommandGroup(after: .help) {
            if let shortcut = shortcut {
                Button(title) { FeedbackCenter.present() }
                    .keyboardShortcut(shortcut)
            } else {
                Button(title) { FeedbackCenter.present() }
            }
        }
    }
}
#endif

// MARK: - Settings Row

/// A ready-made "Send Feedback" row for a Settings screen or any List —
/// the other place users instinctively look for feedback options.
/// Opens the full feedback board (browse, vote, and submit).
///
/// ```swift
/// Section("Support") {
///     FeedbackSettingsRow(workerURL: "https://your-worker.workers.dev")
/// }
/// ```
public struct FeedbackSettingsRow: View {
    let workerURL: String
    let appName: String?
    let appID: String?
    let apiSecret: String?
    let label: String
    let onPresent: (() -> Void)?

    @State private var showingBoard = false

    /// - Parameter onPresent: called when the row is tapped, before the
    ///   board is presented — a hook for analytics or state updates.
    public init(
        workerURL: String,
        appName: String? = nil,
        appID: String? = nil,
        apiSecret: String? = nil,
        label: String = "Send Feedback",
        onPresent: (() -> Void)? = nil
    ) {
        self.workerURL = workerURL
        self.appName = appName
        self.appID = appID
        self.apiSecret = apiSecret
        self.label = label
        self.onPresent = onPresent
    }

    public var body: some View {
        Button {
            onPresent?()
            showingBoard = true
        } label: {
            Label(label, systemImage: "bubble.left.and.bubble.right")
        }
        .sheet(isPresented: $showingBoard) {
            #if os(macOS)
            IndieFeedbackView(workerURL: workerURL, appName: appName, appID: appID, apiSecret: apiSecret)
                .frame(minWidth: 700, minHeight: 450)
            #else
            IndieFeedbackView(workerURL: workerURL, appName: appName, appID: appID, apiSecret: apiSecret)
            #endif
        }
    }
}
