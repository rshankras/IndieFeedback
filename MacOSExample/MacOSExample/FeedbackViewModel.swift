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

    // MARK: - Task Management

    private var fetchTask: Task<Void, Never>?

    // MARK: - Initialization

    /// Creates a FeedbackViewModel.
    /// - Parameter workerURL: Optional custom worker URL. If nil, uses FeedbackConfiguration.shared.workerURL
    init(workerURL: String? = nil) {
        self.workerURL = workerURL ?? FeedbackConfiguration.shared.workerURL
        // Use persistent UUID from Keychain (survives app reinstalls)
        self.deviceID = KeychainHelper.shared.getOrCreateDeviceUUID()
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

        print("📥 [FeedbackVM] Fetching feedback (status: \(status?.rawValue ?? "all"), page: \(page), bustCache: \(bustCache))...")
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

                print("🌐 [FeedbackVM] Request URL: \(urlString)")

                guard let url = URL(string: urlString) else {
                    throw FeedbackError.invalidURL
                }

                // Check for cancellation before making request
                try Task.checkCancellation()

                let (data, response) = try await URLSession.shared.data(from: url)

                // Check for cancellation after network request
                try Task.checkCancellation()

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw FeedbackError.invalidResponse
                }

                print("📡 [FeedbackVM] Response status: \(httpResponse.statusCode)")

                if httpResponse.statusCode == 429 {
                    let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                    throw FeedbackError.rateLimitExceeded(retryAfter: errorResponse.retryAfter ?? 60)
                }

                guard httpResponse.statusCode == 200 else {
                    throw FeedbackError.httpError(statusCode: httpResponse.statusCode)
                }

                let feedbackResponse = try JSONDecoder.feedbackDecoder.decode(FeedbackListResponse.self, from: data)
                print("📦 [FeedbackVM] Decoded \(feedbackResponse.items.count) items")

                // Check for cancellation before updating UI
                try Task.checkCancellation()

                await MainActor.run {
                    self.feedbackItems = feedbackResponse.items
                    self.isLoading = false
                    self.errorMessage = nil
                    print("✅ [FeedbackVM] Updated feedbackItems: \(self.feedbackItems.count) items")
                }
            } catch is CancellationError {
                print("⚠️ [FeedbackVM] Fetch task was cancelled")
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
                print("❌ [FeedbackVM] Error fetching feedback: \(error)")
            }
        }

        await fetchTask?.value
    }

    // MARK: - Submit Feedback

    func submitFeedback(type: FeedbackType, title: String, description: String) async -> Result<Int, Error> {
        guard let url = URL(string: "\(workerURL)/feedback/submit") else {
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
            var urlRequest = URLRequest(url: url)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = try JSONEncoder.feedbackEncoder.encode(request)

            // Debug: Print request body
            if let jsonString = String(data: urlRequest.httpBody ?? Data(), encoding: .utf8) {
                print("📤 Submitting feedback: \(jsonString)")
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
                    print("❌ Server error (\(httpResponse.statusCode)): \(errorString)")
                }
                return .failure(FeedbackError.httpError(statusCode: httpResponse.statusCode))
            }

            let submitResponse = try JSONDecoder.feedbackDecoder.decode(SubmitFeedbackResponse.self, from: data)
            return .success(submitResponse.issueNumber)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Vote on Feedback

    func toggleVote(for feedbackItem: FeedbackItem) async {
        guard let url = URL(string: "\(workerURL)/feedback/\(feedbackItem.id)/vote") else {
            return
        }

        let requestBody = ["deviceID": deviceID, "reaction": "+1"]

        do {
            var urlRequest = URLRequest(url: url)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

            let (data, response) = try await URLSession.shared.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse else {
                return
            }

            if httpResponse.statusCode == 429 {
                let errorResponse = try JSONDecoder.feedbackDecoder.decode(ErrorResponse.self, from: data)
                await MainActor.run {
                    self.errorMessage = "Rate limit exceeded. Try again in \(errorResponse.retryAfter ?? 60) seconds."
                }
                return
            }

            guard httpResponse.statusCode == 200 else {
                return
            }

            let voteResponse = try JSONDecoder.feedbackDecoder.decode(VoteResponse.self, from: data)

            // Update local state optimistically
            await MainActor.run {
                if let index = feedbackItems.firstIndex(where: { $0.id == feedbackItem.id }) {
                    feedbackItems[index].votes = voteResponse.voteCount
                    feedbackItems[index].hasVoted = voteResponse.voted
                }
            }
        } catch {
            print("Error voting: \(error)")
        }
    }

    // MARK: - Add Comment

    func addComment(to feedbackItem: FeedbackItem, comment: String) async -> Result<Void, Error> {
        guard let url = URL(string: "\(workerURL)/feedback/\(feedbackItem.id)/comment") else {
            return .failure(FeedbackError.invalidURL)
        }

        let requestBody = ["deviceID": deviceID, "comment": comment]

        do {
            var urlRequest = URLRequest(url: url)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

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

    // MARK: - Fetch Roadmap

    func fetchRoadmap() async {
        await MainActor.run { isLoading = true }

        do {
            guard let url = URL(string: "\(workerURL)/roadmap?deviceID=\(deviceID)") else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(from: url)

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
            print("Error fetching roadmap: \(error)")
        }
    }

    // MARK: - Fetch Changelog

    func fetchChangelog() async {
        do {
            guard let url = URL(string: "\(workerURL)/changelog") else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(from: url)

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
            print("Error fetching changelog: \(error)")
        }
    }

    // MARK: - Refresh Feedback (Force Fetch)

    func refreshFeedback() async {
        print("🔄 [FeedbackVM] Starting refresh...")
        // Don't clear existing items during refresh to avoid empty state flash
        // Use silentError to avoid showing "cancelled" errors during pull-to-refresh
        // Use bustCache to force fresh data from GitHub
        await fetchFeedback(status: selectedStatus, silentError: true, bustCache: true)
        print("✅ [FeedbackVM] Refresh completed. Total items: \(feedbackItems.count)")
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
            guard let url = URL(string: "\(workerURL)/feedback/\(issueNumber)?deviceID=\(deviceID)") else {
                throw FeedbackError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(from: url)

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
            print("Error fetching feedback detail: \(error)")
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
