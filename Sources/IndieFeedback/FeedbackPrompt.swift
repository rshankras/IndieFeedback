//
//  FeedbackPrompt.swift
//  IndieFeedback
//
//  A smart prompt system that asks for feedback at the right moment.
//
//  Usage:
//  ```swift
//  ContentView()
//      .feedbackPrompt(
//          workerURL: "https://your-worker.workers.dev",
//          trigger: .afterSessions(5),
//          cooldown: .days(30)
//      )
//  ```
//

import SwiftUI

// MARK: - Trigger Conditions

/// Defines when the feedback prompt should appear.
public enum FeedbackTrigger {
    /// Show after a specific number of app sessions
    case afterSessions(Int)

    /// Show after the app has been installed for a certain number of days
    case afterDays(Int)

    /// Show after both conditions are met
    case afterSessionsAndDays(sessions: Int, days: Int)

    /// Show immediately (useful for testing)
    case immediately

    /// Custom trigger with a closure
    case custom(() -> Bool)

    /// Show right after a positive moment: once `FeedbackEvents.record(event)`
    /// has been called `count` times. Asking after the user succeeded at
    /// something converts far better than asking at launch.
    ///
    /// ```swift
    /// // Wherever the user completes something meaningful:
    /// FeedbackEvents.record("export-completed")
    ///
    /// // On your root view:
    /// .feedbackPrompt(workerURL: ..., trigger: .afterEvents("export-completed", count: 3))
    /// ```
    case afterEvents(String, count: Int)
}

// MARK: - Positive-Moment Events

/// Records positive moments (task completions, milestones) that drive
/// `FeedbackTrigger.afterEvents` — so the prompt appears right after the
/// app delivered value, not while the user is starting a task.
public enum FeedbackEvents {
    static let eventRecorded = Notification.Name("IndieFeedbackEventRecorded")

    /// Record one occurrence of a named event (e.g. "export-completed").
    public static func record(_ event: String) {
        let key = counterKey(for: event)
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
        NotificationCenter.default.post(name: eventRecorded, object: event)
    }

    static func count(of event: String) -> Int {
        UserDefaults.standard.integer(forKey: counterKey(for: event))
    }

    private static func counterKey(for event: String) -> String {
        "IndieFeedback_event_\(event)"
    }
}

/// Defines how long to wait before showing the prompt again.
public enum FeedbackCooldown {
    case days(Int)
    case weeks(Int)
    case never  // Only show once ever
}

// MARK: - Prompt Manager

/// Manages the state and logic for showing feedback prompts.
class FeedbackPromptManager: ObservableObject {
    @Published var shouldShowPrompt = false

    private let trigger: FeedbackTrigger
    private let cooldown: FeedbackCooldown
    private let appName: String

    private var userDefaultsPrefix: String {
        "IndieFeedback_\(appName)_"
    }

    private var sessionCountKey: String { userDefaultsPrefix + "sessionCount" }
    private var firstLaunchKey: String { userDefaultsPrefix + "firstLaunch" }
    private var lastPromptKey: String { userDefaultsPrefix + "lastPrompt" }
    private var hasRespondedKey: String { userDefaultsPrefix + "hasResponded" }

    private var eventObserver: NSObjectProtocol?

    init(trigger: FeedbackTrigger, cooldown: FeedbackCooldown, appName: String) {
        self.trigger = trigger
        self.cooldown = cooldown
        self.appName = appName

        recordSession()
        evaluateTrigger()

        // Event-based triggers re-evaluate mid-session, so the prompt
        // appears right after the positive moment — not at next launch
        if case .afterEvents = trigger {
            eventObserver = NotificationCenter.default.addObserver(
                forName: FeedbackEvents.eventRecorded,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.evaluateTrigger()
            }
        }
    }

    deinit {
        if let observer = eventObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func recordSession() {
        let defaults = UserDefaults.standard

        // Record first launch date if not set
        if defaults.object(forKey: firstLaunchKey) == nil {
            defaults.set(Date(), forKey: firstLaunchKey)
        }

        // Increment session count
        let currentCount = defaults.integer(forKey: sessionCountKey)
        defaults.set(currentCount + 1, forKey: sessionCountKey)
    }

    private func evaluateTrigger() {
        // Check cooldown first
        if !isCooldownExpired() {
            return
        }

        // Check if user said "never"
        if case .never = cooldown {
            let hasResponded = UserDefaults.standard.bool(forKey: hasRespondedKey)
            if hasResponded {
                return
            }
        }

        // Evaluate trigger conditions
        let shouldTrigger: Bool
        switch trigger {
        case .afterSessions(let count):
            shouldTrigger = sessionCount >= count

        case .afterDays(let days):
            shouldTrigger = daysSinceFirstLaunch >= days

        case .afterSessionsAndDays(let sessions, let days):
            shouldTrigger = sessionCount >= sessions && daysSinceFirstLaunch >= days

        case .immediately:
            shouldTrigger = true

        case .custom(let condition):
            shouldTrigger = condition()

        case .afterEvents(let event, let count):
            shouldTrigger = FeedbackEvents.count(of: event) >= count
        }

        if shouldTrigger {
            // Small delay for better UX
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self.shouldShowPrompt = true
            }
        }
    }

    private var sessionCount: Int {
        UserDefaults.standard.integer(forKey: sessionCountKey)
    }

    private var daysSinceFirstLaunch: Int {
        guard let firstLaunch = UserDefaults.standard.object(forKey: firstLaunchKey) as? Date else {
            return 0
        }
        return Calendar.current.dateComponents([.day], from: firstLaunch, to: Date()).day ?? 0
    }

    private func isCooldownExpired() -> Bool {
        guard let lastPrompt = UserDefaults.standard.object(forKey: lastPromptKey) as? Date else {
            return true  // Never shown before
        }

        let daysSinceLastPrompt = Calendar.current.dateComponents([.day], from: lastPrompt, to: Date()).day ?? 0

        switch cooldown {
        case .days(let days):
            return daysSinceLastPrompt >= days
        case .weeks(let weeks):
            return daysSinceLastPrompt >= (weeks * 7)
        case .never:
            return false
        }
    }

    func markAsShown() {
        UserDefaults.standard.set(Date(), forKey: lastPromptKey)
    }

    func markAsResponded() {
        UserDefaults.standard.set(true, forKey: hasRespondedKey)
        markAsShown()
    }

    /// Resets all tracking data (useful for testing)
    func reset() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: sessionCountKey)
        defaults.removeObject(forKey: firstLaunchKey)
        defaults.removeObject(forKey: lastPromptKey)
        defaults.removeObject(forKey: hasRespondedKey)
    }
}

// MARK: - Prompt View

struct FeedbackPromptView: View {
    @Environment(\.feedbackTheme) private var theme

    let workerURL: String
    let title: String
    let message: String
    let positiveButtonText: String
    let negativeButtonText: String
    let onDismiss: () -> Void
    let onRespond: () -> Void

    @State private var showingFeedback = false

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.title2)
                    .foregroundColor(theme.accentColor)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(theme.secondaryTextColor)
                }
                .buttonStyle(.plain)
            }

            // Content
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(theme.titleFont)
                    .foregroundColor(theme.textColor)

                Text(message)
                    .font(.subheadline)
                    .foregroundColor(theme.secondaryTextColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Buttons
            HStack(spacing: 12) {
                Button(negativeButtonText) {
                    onDismiss()
                }
                .buttonStyle(.bordered)

                Button(positiveButtonText) {
                    onRespond()
                    showingFeedback = true
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accentColor)
            }
        }
        .padding()
        .background(theme.cardBackground)
        .cornerRadius(16)
        .shadow(color: theme.showShadows ? .black.opacity(0.1) : .clear, radius: 10, x: 0, y: 5)
        .padding()
        .sheet(isPresented: $showingFeedback) {
            #if os(iOS)
            AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL))
            #else
            AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL))
                .frame(minWidth: 400, minHeight: 350)
            #endif
        }
    }
}

// MARK: - Prompt Modifier

struct FeedbackPromptModifier: ViewModifier {
    let workerURL: String
    let appName: String?
    let trigger: FeedbackTrigger
    let cooldown: FeedbackCooldown
    let title: String
    let message: String
    let positiveButtonText: String
    let negativeButtonText: String

    @StateObject private var manager: FeedbackPromptManager

    init(
        workerURL: String,
        appName: String?,
        trigger: FeedbackTrigger,
        cooldown: FeedbackCooldown,
        title: String,
        message: String,
        positiveButtonText: String,
        negativeButtonText: String
    ) {
        self.workerURL = workerURL
        self.appName = appName
        self.trigger = trigger
        self.cooldown = cooldown
        self.title = title
        self.message = message
        self.positiveButtonText = positiveButtonText
        self.negativeButtonText = negativeButtonText

        let resolvedAppName = appName ?? Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "App"
        _manager = StateObject(wrappedValue: FeedbackPromptManager(
            trigger: trigger,
            cooldown: cooldown,
            appName: resolvedAppName
        ))
    }

    func body(content: Content) -> some View {
        ZStack(alignment: .bottom) {
            content

            if manager.shouldShowPrompt {
                FeedbackPromptView(
                    workerURL: workerURL,
                    title: title,
                    message: message,
                    positiveButtonText: positiveButtonText,
                    negativeButtonText: negativeButtonText,
                    onDismiss: {
                        withAnimation {
                            manager.markAsShown()
                            manager.shouldShowPrompt = false
                        }
                    },
                    onRespond: {
                        withAnimation {
                            manager.markAsResponded()
                            manager.shouldShowPrompt = false
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

// MARK: - Public Extension

public extension View {
    /// Adds a smart feedback prompt that appears based on conditions.
    ///
    /// The prompt will appear after the trigger conditions are met and respects
    /// the cooldown period between prompts.
    ///
    /// Example:
    /// ```swift
    /// ContentView()
    ///     .feedbackPrompt(
    ///         workerURL: "https://your-worker.workers.dev",
    ///         trigger: .afterSessions(5),
    ///         cooldown: .days(30)
    ///     )
    /// ```
    ///
    /// With custom messaging:
    /// ```swift
    /// ContentView()
    ///     .feedbackPrompt(
    ///         workerURL: "https://your-worker.workers.dev",
    ///         trigger: .afterSessionsAndDays(sessions: 3, days: 7),
    ///         cooldown: .weeks(4),
    ///         title: "Enjoying MyApp?",
    ///         message: "We'd love to hear what you think!",
    ///         positiveButton: "Share Feedback",
    ///         negativeButton: "Not Now"
    ///     )
    /// ```
    ///
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL
    ///   - appName: Optional app name for storage
    ///   - trigger: When to show the prompt
    ///   - cooldown: How long to wait before showing again
    ///   - title: Prompt title
    ///   - message: Prompt message
    ///   - positiveButton: Text for the positive action button
    ///   - negativeButton: Text for the dismiss button
    func feedbackPrompt(
        workerURL: String,
        appName: String? = nil,
        trigger: FeedbackTrigger = .afterSessions(5),
        cooldown: FeedbackCooldown = .days(30),
        title: String = "How's it going?",
        message: String = "We'd love to hear your feedback to make the app better.",
        positiveButton: String = "Send Feedback",
        negativeButton: String = "Maybe Later"
    ) -> some View {
        self.modifier(FeedbackPromptModifier(
            workerURL: workerURL,
            appName: appName,
            trigger: trigger,
            cooldown: cooldown,
            title: title,
            message: message,
            positiveButtonText: positiveButton,
            negativeButtonText: negativeButton
        ))
    }
}
