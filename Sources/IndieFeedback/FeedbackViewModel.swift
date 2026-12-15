//
//  FeedbackViewModel.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 13/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import Foundation
import Combine

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class FeedbackViewModel: ObservableObject {
    // MARK: - Published Properties

    @Published var feedbackItems: [FeedbackItem] = []
    @Published var roadmapMilestones: [RoadmapMilestone] = []
    @Published var changelogReleases: [ChangelogRelease] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var selectedStatus: FeedbackStatus? = nil

    // MARK: - Configuration

    private let workerURL: String
    private let deviceID: String
    private let appID: String?
    private let apiSecret: String?
    let reported: ReportedContent

    // MARK: - Task Management

    private var fetchTask: Task<Void, Never>?

    // MARK: - Initialization

    /// Creates a FeedbackViewModel.
    /// - Parameters:
    ///   - workerURL: Optional custom worker URL. If nil, uses FeedbackConfiguration.shared.workerURL
    ///   - appID: App identifier for multi-tenant workers. If nil, uses FeedbackConfiguration.shared.appID
    ///   - apiSecret: Shared secret for the worker. If nil, uses FeedbackConfiguration.shared.apiSecret
    init(workerURL: String? = nil, appID: String? = nil, apiSecret: String? = nil) {
        self.workerURL = workerURL ?? FeedbackConfiguration.shared.workerURL
        self.appID = appID ?? FeedbackConfiguration.shared.appID
        self.apiSecret = apiSecret ?? FeedbackConfiguration.shared.apiSecret
        self.reported = ReportedContent(appID: self.appID)
        // Use persistent UUID from Keychain (survives app reinstalls)
        self.deviceID = KeychainHelper.shared.getOrCreateDeviceUUID()
    }

    // MARK: - Request Building

    /// Builds an endpoint URL, appending deviceID and multi-tenant app parameters as needed.
    private func endpointURL(_ path: String, includeDevice: Bool = false) -> URL? {
        var params: [String] = []
        if includeDevice {
            params.append("deviceID=\(deviceID)")
        }
        if let appID = appID {
            params.append("app=\(appID)")
        }
        let query = params.isEmpty ? "" : "?" + params.joined(separator: "&")
        return URL(string: "\(workerURL)\(path)\(query)")
    }

    /// Builds a URLRequest carrying the shared secret header when configured.
    private func authorizedRequest(url: URL, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if let apiSecret = apiSecret {
            request.setValue(apiSecret, forHTTPHeaderField: "X-API-Secret")
        }
        return request
    }

    // MARK: - Device Info

    private var deviceMetadata: FeedbackMetadata {
        #if os(iOS)
        return FeedbackMetadata(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown",
            iosVersion: UIDevice.current.systemVersion,
            deviceModel: UIDevice.current.model
        )
        #elseif os(macOS)
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let osVersionString = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        return FeedbackMetadata(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown",
            iosVersion: osVersionString,  // Using same field for macOS version
            deviceModel: "Mac"
        )
        #endif
    }

    // MARK: - Fetch Feedback List

    func fetchFeedback(status: FeedbackStatus? = nil, page: Int = 1, perPage: Int = 50, silentError: Bool = false, bustCache: Bool = false) async {
        // Cancel any existing fetch task
        fetchTask?.cancel()

        feedbackLog("📥 [FeedbackVM] Fetching feedback (status: \(status?.rawValue ?? "all"), page: \(page), bustCache: \(bustCache))...")
        await MainActor.run { isLoading = true }

        // Create a new task for this fetch
        fetchTask = Task {
            do {
                var urlString = "\(workerURL)/feedback/list?deviceID=\(deviceID)"
                if let status = status {
                    urlString += "&status=\(status.rawValue)"
                }
                urlString += "&page=\(page)&per_page=\(perPage)"

                // Add cache buster for pull-to-refresh
                if bustCache {
                    urlString += "&bustCache=1"
                }

                if let appID = appID {
                    urlString += "&app=\(appID)"
                }

                feedbackLog("🌐 [FeedbackVM] Request URL: \(urlString)")

                guard let url = URL(string: urlString) else {
                    throw FeedbackError.invalidURL
                }

                // Check for cancellation before making request
                try Task.checkCancellation()

                let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))

                // Check for cancellation after network request
                try Task.checkCancellation()

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw FeedbackError.invalidResponse
                }

                feedbackLog("📡 [FeedbackVM] Response status: \(httpResponse.statusCode)")

                if httpResponse.statusCode == 429 {
                    let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                    throw FeedbackError.rateLimitExceeded(retryAfter: errorResponse.retryAfter ?? 60)
                }

                guard httpResponse.statusCode == 200 else {
                    throw FeedbackError.httpError(statusCode: httpResponse.statusCode)
                }

                let feedbackResponse = try JSONDecoder.feedbackDecoder.decode(FeedbackListResponse.self, from: data)
                feedbackLog("📦 [FeedbackVM] Decoded \(feedbackResponse.items.count) items")

                // Check for cancellation before updating UI
                try Task.checkCancellation()

                await MainActor.run {
                    self.feedbackItems = self.reported.visible(feedbackResponse.items)
                    self.isLoading = false
                    self.errorMessage = nil
                    feedbackLog("✅ [FeedbackVM] Updated feedbackItems: \(self.feedbackItems.count) items")
                }
            } catch is CancellationError {
                feedbackLog("⚠️ [FeedbackVM] Fetch task was cancelled")
                await MainActor.run {
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false

                    // Don't show error message for cancelled requests or if silentError is true
                    let isCancelled = (error as NSError).code == NSURLErrorCancelled
                    if !silentError && !isCancelled {
                        self.errorMessage = error.localizedDescription
                    }
                }
                feedbackLog("❌ [FeedbackVM] Error fetching feedback: \(error)")
            }
        }

        await fetchTask?.value
    }

    // MARK: - Submit Feedback

    func submitFeedback(type: FeedbackType, title: String, description: String) async -> Result<Int, Error> {
        guard let url = endpointURL("/feedback/submit") else {
            return .failure(FeedbackError.invalidURL)
        }

        let request = SubmitFeedbackRequest(
            deviceID: deviceID,
            type: type.rawValue,
            title: title,
            description: description,
            metadata: deviceMetadata
        )

        do {
            let urlRequest = authorizedRequest(url: url, method: "POST", body: try JSONEncoder.feedbackEncoder.encode(request))

            // Debug: Print request body
            if let jsonString = String(data: urlRequest.httpBody ?? Data(), encoding: .utf8) {
                feedbackLog("📤 Submitting feedback: \(jsonString)")
            }

            let (data, response) = try await URLSession.shared.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse else {
                return .failure(FeedbackError.invalidResponse)
            }

            if httpResponse.statusCode == 429 {
                let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                return .failure(FeedbackError.rateLimitExceeded(retryAfter: errorResponse.retryAfter ?? 60))
            }

            guard httpResponse.statusCode == 201 else {
                // Debug: Print error response
                if let errorString = String(data: data, encoding: .utf8) {
                    feedbackLog("❌ Server error (\(httpResponse.statusCode)): \(errorString)")
                }
                return .failure(FeedbackError.httpError(statusCode: httpResponse.statusCode))
            }

            let submitResponse = try JSONDecoder.feedbackDecoder.decode(SubmitFeedbackResponse.self, from: data)
            return .success(submitResponse.issueNumber)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Search Feedback (duplicate detection while composing)

    /// Best-effort search for similar existing feedback. Never surfaces
    /// errors — an empty result simply hides the "similar" section.
    func searchFeedback(query: String) async -> [FeedbackItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            return []
        }

        var urlString = "\(workerURL)/feedback/search?q=\(encoded)&deviceID=\(deviceID)"
        if let appID = appID {
            urlString += "&app=\(appID)"
        }
        guard let url = URL(string: urlString) else { return [] }

        do {
            let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return []
            }
            let result = try JSONDecoder.feedbackDecoder.decode(FeedbackListResponse.self, from: data)
            return reported.visible(result.items)
        } catch {
            return []
        }
    }

    // MARK: - Snapshot Fetch (shipped-toast check)

    /// Fetches feedback items without touching any published state.
    /// Used by the "you asked, we built it" tracker.
    func fetchItemsSnapshot(perPage: Int = 100) async -> [FeedbackItem] {
        var urlString = "\(workerURL)/feedback/list?deviceID=\(deviceID)&page=1&per_page=\(perPage)"
        if let appID = appID {
            urlString += "&app=\(appID)"
        }
        guard let url = URL(string: urlString) else { return [] }

        do {
            let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return []
            }
            return try JSONDecoder.feedbackDecoder.decode(FeedbackListResponse.self, from: data).items
        } catch {
            return []
        }
    }

    // MARK: - Vote on Feedback

    @discardableResult
    func toggleVote(for feedbackItem: FeedbackItem) async -> VoteResponse? {
        guard let url = endpointURL("/feedback/\(feedbackItem.id)/vote") else {
            return nil
        }

        let requestBody = ["deviceID": deviceID]

        do {
            let urlRequest = authorizedRequest(url: url, method: "POST", body: try JSONSerialization.data(withJSONObject: requestBody))

            let (data, response) = try await URLSession.shared.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse else {
                return nil
            }

            if httpResponse.statusCode == 429 {
                let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                await MainActor.run {
                    self.errorMessage = "Rate limit exceeded. Try again in \(errorResponse.retryAfter ?? 60) seconds."
                }
                return nil
            }

            guard httpResponse.statusCode == 200 else {
                return nil
            }

            let voteResponse = try JSONDecoder.feedbackDecoder.decode(VoteResponse.self, from: data)

            // Update local state optimistically
            await MainActor.run {
                if let index = feedbackItems.firstIndex(where: { $0.id == feedbackItem.id }) {
                    feedbackItems[index].votes = voteResponse.voteCount
                    feedbackItems[index].hasVoted = voteResponse.voted
                }
            }
            return voteResponse
        } catch {
            feedbackLog("Error voting: \(error)")
            return nil
        }
    }

    // MARK: - Add Comment

    func addComment(to feedbackItem: FeedbackItem, comment: String) async -> Result<Void, Error> {
        guard let url = endpointURL("/feedback/\(feedbackItem.id)/comment") else {
            return .failure(FeedbackError.invalidURL)
        }

        let requestBody = ["deviceID": deviceID, "comment": comment]

        do {
            let urlRequest = authorizedRequest(url: url, method: "POST", body: try JSONSerialization.data(withJSONObject: requestBody))

            let (data, response) = try await URLSession.shared.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse else {
                return .failure(FeedbackError.invalidResponse)
            }

            if httpResponse.statusCode == 429 {
                let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                return .failure(FeedbackError.rateLimitExceeded(retryAfter: errorResponse.retryAfter ?? 60))
            }

            guard httpResponse.statusCode == 201 else {
                return .failure(FeedbackError.httpError(statusCode: httpResponse.statusCode))
            }

            return .success(())
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Report

    /// Reports a post, or one of its comments, to the developer and hides it
    /// on this device. It stays hidden even if the report can't be sent.
    @discardableResult
    func report(_ feedbackItem: FeedbackItem, commentID: Int? = nil) async -> Bool {
        if let commentID {
            reported.hideComment(commentID)
        } else {
            reported.hideItem(feedbackItem.id)
            await MainActor.run { feedbackItems.removeAll { $0.id == feedbackItem.id } }
        }

        guard let url = endpointURL("/feedback/\(feedbackItem.id)/report") else { return false }
        var requestBody: [String: Any] = ["deviceID": deviceID]
        if let commentID { requestBody["commentID"] = commentID }

        do {
            let urlRequest = authorizedRequest(url: url, method: "POST", body: try JSONSerialization.data(withJSONObject: requestBody))
            let (_, response) = try await URLSession.shared.data(for: urlRequest)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            feedbackLog("Error reporting: \(error)")
            return false
        }
    }

    // MARK: - Fetch Roadmap

    func fetchRoadmap() async {
        await MainActor.run { isLoading = true }

        do {
            guard let url = endpointURL("/roadmap", includeDevice: true) else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))

            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw FeedbackError.invalidResponse
            }

            let roadmapResponse = try JSONDecoder.feedbackDecoder.decode(RoadmapResponse.self, from: data)

            await MainActor.run {
                self.roadmapMilestones = roadmapResponse.milestones
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.errorMessage = error.localizedDescription
            }
            feedbackLog("Error fetching roadmap: \(error)")
        }
    }

    // MARK: - Fetch Changelog

    func fetchChangelog() async {
        do {
            guard let url = endpointURL("/changelog") else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))

            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw FeedbackError.invalidResponse
            }

            let changelogResponse = try JSONDecoder.feedbackDecoder.decode(ChangelogResponse.self, from: data)

            await MainActor.run {
                self.changelogReleases = changelogResponse.releases
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
            }
            feedbackLog("Error fetching changelog: \(error)")
        }
    }

    // MARK: - Refresh Feedback (Force Fetch)

    func refreshFeedback() async {
        feedbackLog("🔄 [FeedbackVM] Starting refresh...")
        // Don't clear existing items during refresh to avoid empty state flash
        // Use silentError to avoid showing "cancelled" errors during pull-to-refresh
        // Use bustCache to force fresh data from GitHub
        await fetchFeedback(status: selectedStatus, silentError: true, bustCache: true)
        feedbackLog("✅ [FeedbackVM] Refresh completed. Total items: \(feedbackItems.count)")
    }

    // MARK: - Filter by Status

    func filterByStatus(_ status: FeedbackStatus?) {
        selectedStatus = status
        Task {
            await fetchFeedback(status: status)
        }
    }

    // MARK: - Fetch Feedback Detail (with comments)

    func fetchFeedbackDetail(issueNumber: Int) async -> FeedbackItem? {
        do {
            guard let url = endpointURL("/feedback/\(issueNumber)", includeDevice: true) else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(for: authorizedRequest(url: url))

            guard let httpResponse = response as? HTTPURLResponse else {
                throw FeedbackError.invalidResponse
            }

            if httpResponse.statusCode == 429 {
                let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                throw FeedbackError.rateLimitExceeded(retryAfter: errorResponse.retryAfter ?? 60)
            }

            guard httpResponse.statusCode == 200 else {
                throw FeedbackError.httpError(statusCode: httpResponse.statusCode)
            }

            let detailedItem = try JSONDecoder.feedbackDecoder.decode(FeedbackItem.self, from: data)
            return detailedItem
        } catch {
            feedbackLog("Error fetching feedback detail: \(error)")
            await MainActor.run {
                self.errorMessage = error.localizedDescription
            }
            return nil
        }
    }
}

// MARK: - Feedback Error

enum FeedbackError: LocalizedError {
    case invalidURL
    case invalidResponse
    case httpError(statusCode: Int)
    case rateLimitExceeded(retryAfter: Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidResponse:
            return "Invalid response from server"
        case .httpError(let statusCode):
            return "HTTP error: \(statusCode)"
        case .rateLimitExceeded(let retryAfter):
            return "Rate limit exceeded. Try again in \(retryAfter) seconds."
        }
    }
}
