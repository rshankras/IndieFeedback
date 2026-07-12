//
//  FeedbackShipped.swift
//  IndieFeedback
//
//  "You asked, we built it" — detects when feedback this device voted for
//  moves to completed/released, and celebrates with a one-time toast.
//  This closes the loop that turns one-time submitters into repeat
//  contributors, and it needs zero extra backend support: the list
//  endpoint already returns per-device vote status, so the client just
//  diffs statuses against a locally cached snapshot.
//
//  Usage:
//  ```swift
//  ContentView()
//      .feedbackShippedToast(workerURL: "https://your-worker.workers.dev")
//  ```
//

import SwiftUI

// MARK: - Tracker

/// Tracks the statuses of items this device voted for and detects
/// transitions into `completed`/`released` between app sessions.
final class FeedbackShippedTracker: ObservableObject {
    @Published var shippedItems: [FeedbackItem] = []

    private let appName: String
    private let minCheckInterval: TimeInterval = 6 * 60 * 60  // 6 hours

    private var snapshotKey: String { "IndieFeedback_\(appName)_shippedSnapshot" }
    private var lastCheckKey: String { "IndieFeedback_\(appName)_shippedLastCheck" }

    private static let shippedStatuses: Set<FeedbackStatus> = [.completed, .released]

    init(appName: String) {
        self.appName = appName
    }

    func checkIfDue(using viewModel: FeedbackViewModel) async {
        let defaults = UserDefaults.standard
        if let lastCheck = defaults.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(lastCheck) < minCheckInterval {
            return
        }
        defaults.set(Date(), forKey: lastCheckKey)

        let items = await viewModel.fetchItemsSnapshot()
        let votedItems = items.filter { $0.hasVoted }
        guard !votedItems.isEmpty else { return }

        let previous = loadSnapshot()

        // First run: baseline silently — never celebrate history.
        if previous.isEmpty {
            saveSnapshot(for: votedItems)
            return
        }

        // Newly shipped = voted items now completed/released whose
        // previously known status wasn't. Items we've never seen before
        // are baselined without a toast (they may have shipped long ago).
        let newlyShipped = votedItems.filter { item in
            guard Self.shippedStatuses.contains(item.status),
                  let previousStatus = previous[item.id] else { return false }
            return !Self.shippedStatuses.contains(previousStatus)
        }

        saveSnapshot(for: votedItems)

        if !newlyShipped.isEmpty {
            await MainActor.run {
                withAnimation {
                    self.shippedItems = newlyShipped
                }
            }
        }
    }

    func dismissToast() {
        withAnimation {
            shippedItems = []
        }
    }

    private func loadSnapshot() -> [Int: FeedbackStatus] {
        guard let stored = UserDefaults.standard.dictionary(forKey: snapshotKey) as? [String: String] else {
            return [:]
        }
        var snapshot: [Int: FeedbackStatus] = [:]
        for (key, value) in stored {
            if let id = Int(key), let status = FeedbackStatus(rawValue: value) {
                snapshot[id] = status
            }
        }
        return snapshot
    }

    private func saveSnapshot(for items: [FeedbackItem]) {
        let stored = Dictionary(uniqueKeysWithValues: items.map { (String($0.id), $0.status.rawValue) })
        UserDefaults.standard.set(stored, forKey: snapshotKey)
    }
}

// MARK: - Toast View

struct FeedbackShippedToast: View {
    @Environment(\.feedbackTheme) private var theme

    let items: [FeedbackItem]
    let onSeeWhatsNew: () -> Void
    let onDismiss: () -> Void

    private var message: String {
        if items.count == 1, let item = items.first {
            return "“\(item.title)” just shipped. Thanks for voting on it!"
        }
        return "\(items.count) things you voted for just shipped. Thanks for helping shape the app!"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("🎉")
                    .font(.title2)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(theme.secondaryTextColor)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("You asked, we built it!")
                    .font(theme.titleFont)
                    .foregroundColor(theme.textColor)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(theme.secondaryTextColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Spacer()
                Button("See What's New", action: onSeeWhatsNew)
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accentColor)
            }
        }
        .padding()
        .background(theme.cardBackground)
        .cornerRadius(16)
        .shadow(color: theme.showShadows ? .black.opacity(0.1) : .clear, radius: 10, x: 0, y: 5)
        .padding()
    }
}

// MARK: - Modifier

struct FeedbackShippedModifier: ViewModifier {
    let workerURL: String
    let appName: String

    @StateObject private var tracker: FeedbackShippedTracker
    @StateObject private var viewModel: FeedbackViewModel
    @State private var showingBoard = false

    init(workerURL: String, appName: String?, appID: String?, apiSecret: String?) {
        self.workerURL = workerURL
        let resolvedAppName = appName ?? Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "App"
        self.appName = resolvedAppName
        _tracker = StateObject(wrappedValue: FeedbackShippedTracker(appName: resolvedAppName))
        _viewModel = StateObject(wrappedValue: FeedbackViewModel(workerURL: workerURL, appID: appID, apiSecret: apiSecret))
    }

    func body(content: Content) -> some View {
        ZStack(alignment: .bottom) {
            content

            if !tracker.shippedItems.isEmpty {
                FeedbackShippedToast(
                    items: tracker.shippedItems,
                    onSeeWhatsNew: {
                        showingBoard = true
                        tracker.dismissToast()
                    },
                    onDismiss: {
                        tracker.dismissToast()
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            await tracker.checkIfDue(using: viewModel)
        }
        .sheet(isPresented: $showingBoard) {
            #if os(macOS)
            IndieFeedbackView(workerURL: workerURL, appName: appName)
                .frame(minWidth: 700, minHeight: 450)
            #else
            IndieFeedbackView(workerURL: workerURL, appName: appName)
            #endif
        }
    }
}

// MARK: - Public Extension

public extension View {
    /// Shows a one-time celebratory toast when feedback this user voted
    /// for ships ("You asked, we built it!").
    ///
    /// The check runs at most every 6 hours, diffs vote statuses against
    /// a locally cached snapshot, and never celebrates items that were
    /// already shipped when first seen.
    ///
    /// Example:
    /// ```swift
    /// ContentView()
    ///     .feedbackShippedToast(workerURL: "https://your-worker.workers.dev")
    /// ```
    ///
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL
    ///   - appName: Optional app name for local storage
    ///   - appID: App identifier for multi-tenant workers
    ///   - apiSecret: Shared secret, if your worker requires one
    func feedbackShippedToast(
        workerURL: String,
        appName: String? = nil,
        appID: String? = nil,
        apiSecret: String? = nil
    ) -> some View {
        self.modifier(FeedbackShippedModifier(
            workerURL: workerURL,
            appName: appName,
            appID: appID,
            apiSecret: apiSecret
        ))
    }
}
