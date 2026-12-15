//
//  ReportedContentTests.swift
//  IndieFeedbackTests
//
//  Report hides a post or comment on this device, per app (#3, #4).
//

import Foundation
import Testing
@testable import IndieFeedback

@Suite("Reported content")
struct ReportedContentTests {
    /// A throwaway defaults suite per test, so tests never touch real settings.
    private func freshDefaults() -> UserDefaults {
        let name = "IndieFeedbackTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func item(_ id: Int) -> FeedbackItem {
        FeedbackItem(id: id, title: "Item \(id)", description: nil, type: .feature, status: .open,
                     votes: 0, hasVoted: false, createdAt: .now, updatedAt: .now,
                     url: "https://example.com/\(id)", commentCount: 0, comments: nil)
    }

    private func comment(_ id: Int) -> FeedbackComment {
        FeedbackComment(id: id, body: "Comment \(id)", createdAt: .now, author: "someone")
    }

    @Test("A reported post is hidden; the others stay")
    func reportedPostIsHidden() {
        let reported = ReportedContent(appID: "app", defaults: freshDefaults())
        reported.hideItem(2)
        #expect(reported.visible([item(1), item(2), item(3)]).map(\.id) == [1, 3])
    }

    @Test("A reported comment is hidden; the others stay")
    func reportedCommentIsHidden() {
        let reported = ReportedContent(appID: "app", defaults: freshDefaults())
        reported.hideComment(20)
        #expect(reported.visible([comment(10), comment(20)]).map(\.id) == [10])
    }

    @Test("Reports survive a relaunch (a new instance reads them back)")
    func reportsPersist() {
        let defaults = freshDefaults()
        ReportedContent(appID: "app", defaults: defaults).hideItem(7)
        #expect(ReportedContent(appID: "app", defaults: defaults).itemIDs == [7])
    }

    @Test("Reports in one app don't hide posts in another")
    func reportsAreScopedPerApp() {
        let defaults = freshDefaults()
        ReportedContent(appID: "chantflow", defaults: defaults).hideItem(5)
        let other = ReportedContent(appID: "datetime", defaults: defaults)
        #expect(other.visible([item(5)]).map(\.id) == [5])
    }

    @Test("Reporting a post doesn't hide a comment with the same number")
    func postsAndCommentsAreSeparate() {
        let reported = ReportedContent(appID: "app", defaults: freshDefaults())
        reported.hideItem(4)
        #expect(reported.visible([comment(4)]).map(\.id) == [4])
    }
}
