//
//  FeedbackModels.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 13/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import Foundation

// MARK: - Feedback Item

struct FeedbackItem: Identifiable, Codable, Hashable {
    let id: Int  // GitHub issue number
    let title: String
    let description: String?
    let type: FeedbackType
    let status: FeedbackStatus
    var votes: Int
    var hasVoted: Bool
    let createdAt: Date
    let updatedAt: Date
    let url: String
    let commentCount: Int?  // Optional - only present in list endpoint
    var comments: [FeedbackComment]?

    enum CodingKeys: String, CodingKey {
        case id, title, description, type, status, votes, hasVoted
        case createdAt, updatedAt, url, commentCount, comments
    }
}

// MARK: - Feedback Type

enum FeedbackType: String, Codable, CaseIterable {
    case bug = "bug"
    case feature = "feature"

    var displayName: String {
        switch self {
        case .bug: return "Bug Report"
        case .feature: return "Feature Request"
        }
    }

    var icon: String {
        switch self {
        case .bug: return "ant.circle.fill"
        case .feature: return "lightbulb.fill"
        }
    }

    var color: String {
        switch self {
        case .bug: return "systemRed"
        case .feature: return "systemBlue"
        }
    }
}

extension FeedbackType {
    /// Lightweight heuristic used by the compose view to pre-select the type.
    /// The user can always override with one tap.
    static func infer(from text: String) -> FeedbackType {
        let lowered = text.lowercased()
        let bugSignals = [
            "crash", "bug", "broken", "error", "fail", "wrong",
            "doesn't work", "does not work", "doesnt work", "not working",
            "freeze", "frozen", "stuck", "glitch", "can't", "cannot",
            "problem", "slow", "lag", "blank screen"
        ]
        return bugSignals.contains(where: lowered.contains) ? .bug : .feature
    }
}

// MARK: - Feedback Status

enum FeedbackStatus: String, Codable, CaseIterable {
    case open = "open"
    case planned = "planned"
    case inProgress = "in-progress"
    case completed = "completed"
    case released = "released"
    case closed = "closed"

    var displayName: String {
        switch self {
        case .open: return "Open"
        case .planned: return "Planned"
        case .inProgress: return "In Progress"
        case .completed: return "Completed"
        case .released: return "Released"
        case .closed: return "Closed"
        }
    }

    var icon: String {
        switch self {
        case .open: return "circle"
        case .planned: return "calendar"
        case .inProgress: return "arrow.clockwise"
        case .completed: return "checkmark.circle"
        case .released: return "arrow.up.circle.fill"
        case .closed: return "xmark.circle"
        }
    }

    var color: String {
        switch self {
        case .open: return "systemGray"
        case .planned: return "systemYellow"
        case .inProgress: return "systemBlue"
        case .completed: return "systemGreen"
        case .released: return "systemPurple"
        case .closed: return "systemGray"
        }
    }
}

// MARK: - Feedback Comment

struct FeedbackComment: Identifiable, Codable, Hashable {
    let id: Int
    let body: String
    let createdAt: Date
    let author: String

    var isFromDeveloper: Bool {
        // Check if comment is from repository owner/collaborators
        // For now, we'll mark any non-app comments as developer
        return !body.contains("Submitted via app")
    }
}

// MARK: - Roadmap Milestone

struct RoadmapMilestone: Identifiable, Codable, Hashable {
    let id: Int
    let title: String
    let description: String?
    let dueDate: Date?
    let progress: Int  // 0-100
    let openIssues: Int
    let closedIssues: Int
    let state: String  // "open" or "closed"
    let url: String

    var totalIssues: Int {
        openIssues + closedIssues
    }

    var isOverdue: Bool {
        guard let dueDate = dueDate else { return false }
        return dueDate < Date() && state == "open"
    }
}

// MARK: - Changelog Release

struct ChangelogRelease: Identifiable, Codable, Hashable {
    let id: String
    let version: String
    let name: String?
    let description: String?
    let publishedAt: Date
    let url: String

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter.string(from: publishedAt)
    }
}

// MARK: - Submit Feedback Request

struct SubmitFeedbackRequest: Codable {
    let deviceID: String
    let type: String  // "bug" or "feature"
    let title: String
    let description: String
    let metadata: FeedbackMetadata
}

struct FeedbackMetadata: Codable {
    let appVersion: String
    let iosVersion: String
    let deviceModel: String
}

// MARK: - API Responses

struct FeedbackListResponse: Codable {
    let items: [FeedbackItem]
    let totalCount: Int
    let page: Int
    let perPage: Int
}

struct SubmitFeedbackResponse: Codable {
    let success: Bool
    let issueNumber: Int
    let url: String
}

struct VoteResponse: Codable {
    let success: Bool
    let voted: Bool
    let voteCount: Int
}

struct CommentResponse: Codable {
    let success: Bool
    let commentID: Int
    let url: String
}

struct RoadmapResponse: Codable {
    let milestones: [RoadmapMilestone]
}

struct ChangelogResponse: Codable {
    let releases: [ChangelogRelease]
}

struct ErrorResponse: Codable {
    let error: String
    let message: String?
    let retryAfter: Int?
}

// MARK: - Date Decoding Strategy

extension JSONDecoder {
    static var feedbackDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

extension JSONEncoder {
    static var feedbackEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        // Don't convert keys - use camelCase as-is for API compatibility
        return encoder
    }
}
