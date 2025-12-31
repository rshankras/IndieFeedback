//
//  FeedbackDetailView.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 13/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct FeedbackDetailView: View {
    @Environment(\.dismiss) var dismiss
    let feedbackItem: FeedbackItem
    @ObservedObject var viewModel: FeedbackViewModel

    @State private var detailedItem: FeedbackItem?
    @State private var isLoadingDetails = true
    @State private var commentText = ""
    @State private var isSubmittingComment = false
    @State private var showingAlert = false
    @State private var alertMessage = ""

    var currentItem: FeedbackItem {
        detailedItem ?? feedbackItem
    }

    var body: some View {
        NavigationView {
            ZStack {
                if isLoadingDetails {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .gray))
                        .scaleEffect(2)
                } else {
                    mainContent
                }
            }
            .navigationTitle("Feedback")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    doneButton
                }
            }
            #else
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    doneButton
                }
            }
            #endif
            .alert("Comment Posted", isPresented: $showingAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
        }
        .onAppear {
            loadDetails()
        }
    }

    private var doneButton: some View {
        Button("Done") {
            dismiss()
        }
        .foregroundColor(Color.accentColor)
    }

    private var mainContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                voteButton
                commentsSection
                addCommentSection
            }
            .padding(.vertical)
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Type Badge
            HStack {
                Label(currentItem.type.displayName, systemImage: currentItem.type.icon)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(currentItem.type == .bug ? .red : Color.accentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background((currentItem.type == .bug ? Color.red : Color.accentColor).opacity(0.1))
                    .cornerRadius(8)

                Spacer()

                StatusBadge(status: currentItem.status)
            }

            // Title
            Text(currentItem.title)
                .font(.title2)
                .fontWeight(.bold)

            // Description
            if let description = currentItem.description, !description.isEmpty {
                Text(description)
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            // Metadata
            HStack(spacing: 16) {
                Label("\(currentItem.votes) votes", systemImage: "hand.thumbsup")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Label(currentItem.createdAt.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(cardBackground)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
    }

    private var cardBackground: Color {
        #if os(iOS)
        return Color(UIColor.systemBackground)
        #else
        return Color(NSColor.windowBackgroundColor)
        #endif
    }

    private var textFieldBackground: Color {
        #if os(iOS)
        return Color(UIColor.systemGray6)
        #else
        return Color(NSColor.controlBackgroundColor)
        #endif
    }

    private var voteButton: some View {
        Button(action: {
            Task {
                await toggleVoteAndRefresh()
            }
        }) {
            HStack {
                Image(systemName: currentItem.hasVoted ? "hand.thumbsup.fill" : "hand.thumbsup")
                Text(currentItem.hasVoted ? "Voted" : "Vote for this")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(currentItem.hasVoted ? Color.accentColor : Color.accentColor.opacity(0.1))
            .foregroundColor(currentItem.hasVoted ? .white : Color.accentColor)
            .cornerRadius(12)
        }
        .padding(.horizontal)
    }

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Comments")
                    .font(.headline)
                Spacer()
                Text("\(currentItem.comments?.count ?? 0)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            if let comments = currentItem.comments, !comments.isEmpty {
                ForEach(comments) { comment in
                    CommentRow(comment: comment)
                }
            } else {
                Text("No comments yet. Be the first to comment!")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .italic()
                    .padding(.horizontal)
            }
        }
    }

    private var addCommentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Comment")
                .font(.headline)
                .padding(.horizontal)

            VStack(spacing: 12) {
                TextEditor(text: $commentText)
                    .frame(height: 100)
                    .padding(8)
                    .background(textFieldBackground)
                    .cornerRadius(8)

                Button(action: submitComment) {
                    if isSubmittingComment {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("Post Comment")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(commentText.isEmpty ? Color.gray : Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(12)
                .disabled(commentText.isEmpty || isSubmittingComment)
            }
            .padding(.horizontal)
        }
    }

    private func loadDetails() {
        Task {
            let detailed = await viewModel.fetchFeedbackDetail(issueNumber: feedbackItem.id)
            await MainActor.run {
                self.detailedItem = detailed
                self.isLoadingDetails = false
            }
        }
    }

    private func toggleVoteAndRefresh() async {
        await viewModel.toggleVote(for: currentItem)

        // Refresh details to get updated vote count
        let updated = await viewModel.fetchFeedbackDetail(issueNumber: feedbackItem.id)
        await MainActor.run {
            self.detailedItem = updated
        }
    }

    private func submitComment() {
        guard !commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        isSubmittingComment = true

        Task {
            let result = await viewModel.addComment(to: currentItem, comment: commentText)

            await MainActor.run {
                isSubmittingComment = false

                switch result {
                case .success:
                    alertMessage = "Your comment has been posted!"
                    showingAlert = true
                    commentText = ""

                    // Refresh to show new comment
                    Task {
                        let updated = await viewModel.fetchFeedbackDetail(issueNumber: feedbackItem.id)
                        await MainActor.run {
                            self.detailedItem = updated
                        }
                    }

                case .failure(let error):
                    if let feedbackError = error as? FeedbackError {
                        alertMessage = "Error: \(feedbackError.localizedDescription)"
                    } else {
                        alertMessage = "Failed to post comment. Please try again."
                    }
                    showingAlert = true
                }
            }
        }
    }
}

// MARK: - Comment Row

struct CommentRow: View {
    let comment: FeedbackComment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            Text(cleanedCommentBody)
                .font(.body)
                .foregroundColor(.primary)
        }
        .padding()
        .background(cardBackground)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
        .padding(.horizontal)
    }

    private var headerRow: some View {
        HStack {
            Text(comment.author)
                .font(.subheadline)
                .fontWeight(.semibold)

            if comment.isFromDeveloper {
                Text("DEVELOPER")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor)
                    .cornerRadius(4)
            }

            Spacer()

            Text(comment.createdAt.formatted(date: .abbreviated, time: .omitted))
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var cardBackground: Color {
        #if os(iOS)
        return Color(UIColor.systemBackground)
        #else
        return Color(NSColor.windowBackgroundColor)
        #endif
    }

    /// Remove the "Submitted via app" metadata from the comment body for display
    private var cleanedCommentBody: String {
        // Remove the metadata line that looks like: "— Submitted via app (16FB2FDF...)"
        let pattern = "\\n\\n\\*— Submitted via app \\([A-F0-9]{8}...\\)\\*"
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let range = NSRange(comment.body.startIndex..., in: comment.body)
            let cleaned = regex.stringByReplacingMatches(in: comment.body, options: [], range: range, withTemplate: "")
            return cleaned
        }
        return comment.body
    }
}

// MARK: - Preview

struct FeedbackDetailView_Previews: PreviewProvider {
    static var previews: some View {
        FeedbackDetailView(
            feedbackItem: FeedbackItem(
                id: 1,
                title: "Add Dark Mode",
                description: "Would love to see dark mode support",
                type: .feature,
                status: .planned,
                votes: 42,
                hasVoted: false,
                createdAt: Date(),
                updatedAt: Date(),
                url: "https://github.com",
                commentCount: 3,
                comments: [
                    FeedbackComment(id: 1, body: "Great idea!", createdAt: Date(), author: "user1"),
                    FeedbackComment(id: 2, body: "We're working on this!", createdAt: Date(), author: "developer")
                ]
            ),
            viewModel: FeedbackViewModel()
        )
    }
}
