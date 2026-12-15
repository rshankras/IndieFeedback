//
//  FeedbackReporting.swift
//  IndieFeedback
//
//  Posts and comments are public, so people need a way to report the ones
//  they find objectionable (App Store guideline 1.2). Reporting flags the
//  post for the developer through the worker and hides it on this device.
//

import Foundation

/// Posts and comments this device has reported. They stay hidden here.
struct ReportedContent {
    private let defaults: UserDefaults
    private let itemsKey: String
    private let commentsKey: String

    init(appID: String?, defaults: UserDefaults = .standard) {
        let scope = appID ?? "default"
        self.defaults = defaults
        self.itemsKey = "IndieFeedback.reportedItems.\(scope)"
        self.commentsKey = "IndieFeedback.reportedComments.\(scope)"
    }

    var itemIDs: Set<Int> { Set(defaults.array(forKey: itemsKey) as? [Int] ?? []) }
    var commentIDs: Set<Int> { Set(defaults.array(forKey: commentsKey) as? [Int] ?? []) }

    func hideItem(_ id: Int) { defaults.set(Array(itemIDs.union([id])), forKey: itemsKey) }
    func hideComment(_ id: Int) { defaults.set(Array(commentIDs.union([id])), forKey: commentsKey) }

    func visible(_ items: [FeedbackItem]) -> [FeedbackItem] {
        let hidden = itemIDs
        return items.filter { !hidden.contains($0.id) }
    }

    func visible(_ comments: [FeedbackComment]) -> [FeedbackComment] {
        let hidden = commentIDs
        return comments.filter { !hidden.contains($0.id) }
    }
}

/// Logging that exists only in debug builds: request bodies and URLs carry
/// the device ID and what people typed.
@inline(__always)
func feedbackLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print(message())
    #endif
}
