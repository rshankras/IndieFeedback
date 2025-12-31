//
//  IndieFeedbackView.swift
//  IndieFeedback
//
//  A reusable feedback component for iOS and macOS apps.
//  Simply add this view to your app to enable user feedback.
//
//  Usage:
//  ```swift
//  IndieFeedbackView(workerURL: "https://your-worker.workers.dev")
//  ```
//
//  Created by Ravi Shankar on 31/12/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import SwiftUI

/// A ready-to-use feedback view for collecting user feedback.
///
/// Example usage:
/// ```swift
/// // In a sheet or navigation destination:
/// IndieFeedbackView(workerURL: "https://your-feedback.workers.dev")
///
/// // Or with custom app name:
/// IndieFeedbackView(
///     workerURL: "https://your-feedback.workers.dev",
///     appName: "MyApp"
/// )
/// ```
public struct IndieFeedbackView: View {
    @StateObject private var viewModel: FeedbackViewModel

    @State private var searchText = ""
    @State private var selectedTypeFilter: FeedbackTypeFilter = .all
    @State private var showingAddFeedback = false
    @State private var selectedItem: FeedbackItem?

    private let appName: String

    /// Creates a new IndieFeedbackView.
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL (e.g., "https://myapp-feedback.workers.dev")
    ///   - appName: Your app's name for Keychain storage (defaults to bundle name)
    public init(workerURL: String, appName: String? = nil) {
        let resolvedAppName = appName ?? Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "App"
        self.appName = resolvedAppName

        // Configure the shared configuration
        FeedbackConfiguration.shared.configure(
            workerURL: workerURL,
            appName: resolvedAppName
        )

        // Initialize view model
        _viewModel = StateObject(wrappedValue: FeedbackViewModel(workerURL: workerURL))
    }

    enum FeedbackTypeFilter: String, CaseIterable {
        case all = "All"
        case bugs = "Bugs"
        case features = "Features"
    }

    var filteredItems: [FeedbackItem] {
        var items = viewModel.feedbackItems

        // Filter by type
        switch selectedTypeFilter {
        case .all:
            break
        case .bugs:
            items = items.filter { $0.type == .bug }
        case .features:
            items = items.filter { $0.type == .feature }
        }

        // Filter by search
        if !searchText.isEmpty {
            items = items.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                ($0.description?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }

        return items
    }

    public var body: some View {
        #if os(macOS)
        macOSLayout
        #else
        iOSLayout
        #endif
    }

    // MARK: - iOS Layout

    #if os(iOS)
    private var iOSLayout: some View {
        NavigationView {
            contentList
                .navigationTitle("Feedback")
                .searchable(text: $searchText, prompt: "Search feedback")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showingAddFeedback = true }) {
                            Image(systemName: "plus.circle.fill")
                        }
                    }
                }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear { loadFeedback() }
        .sheet(isPresented: $showingAddFeedback) {
            AddFeedbackView(viewModel: viewModel)
        }
        .sheet(item: $selectedItem) { item in
            FeedbackDetailView(feedbackItem: item, viewModel: viewModel)
        }
    }
    #endif

    // MARK: - macOS Layout

    #if os(macOS)
    private var macOSLayout: some View {
        NavigationSplitView {
            List(filteredItems, selection: $selectedItem) { item in
                SidebarRow(item: item)
                    .tag(item)
            }
            .navigationTitle("Feedback")
            .searchable(text: $searchText, prompt: "Search feedback")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: { showingAddFeedback = true }) {
                        Image(systemName: "plus")
                    }
                    .help("Add new feedback")
                }
                ToolbarItem(placement: .automatic) {
                    Button(action: { Task { await viewModel.refreshFeedback() } }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh")
                }
            }
        } detail: {
            if let item = selectedItem {
                DetailPane(item: item, viewModel: viewModel)
            } else {
                ContentUnavailableView(
                    "Select Feedback",
                    systemImage: "bubble.left.and.bubble.right.fill",
                    description: Text("Choose an item from the sidebar")
                )
            }
        }
        .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 400)
        .onAppear { loadFeedback() }
        .sheet(isPresented: $showingAddFeedback) {
            AddFeedbackView(viewModel: viewModel)
                .frame(minWidth: 400, minHeight: 300)
        }
    }
    #endif

    // MARK: - Shared Content List

    private var contentList: some View {
        VStack(spacing: 0) {
            // Type Filter
            Picker("Filter", selection: $selectedTypeFilter) {
                ForEach(FeedbackTypeFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding()

            if viewModel.isLoading {
                Spacer()
                ProgressView()
                Spacer()
            } else if filteredItems.isEmpty {
                Spacer()
                emptyState
                Spacer()
            } else {
                List {
                    ForEach(filteredItems) { item in
                        FeedbackRowView(item: item, viewModel: viewModel)
                            .contentShape(Rectangle())
                            .onTapGesture { selectedItem = item }
                    }
                }
                .listStyle(.plain)
                .refreshable {
                    await viewModel.refreshFeedback()
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 50))
                .foregroundColor(.secondary)
            Text("No feedback yet")
                .font(.headline)
            Text("Be the first to submit feedback!")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }

    private func loadFeedback() {
        if viewModel.feedbackItems.isEmpty {
            Task { await viewModel.fetchFeedback() }
        }
    }
}

// MARK: - Feedback Row View

private struct FeedbackRowView: View {
    let item: FeedbackItem
    @ObservedObject var viewModel: FeedbackViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Vote button
            Button(action: {
                Task { await viewModel.toggleVote(for: item) }
            }) {
                VStack(spacing: 2) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                    Text("\(item.votes)")
                        .font(.caption.bold())
                }
                .foregroundColor(item.hasVoted ? .white : .accentColor)
                .frame(width: 44, height: 44)
                .background(item.hasVoted ? Color.accentColor : Color.accentColor.opacity(0.1))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)

            // Content
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: item.type == .bug ? "ant.circle.fill" : "lightbulb.fill")
                        .foregroundColor(item.type == .bug ? .red : .orange)
                        .font(.caption)
                    Text(item.title)
                        .fontWeight(.medium)
                        .lineLimit(2)
                }

                if let description = item.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                HStack {
                    Text(item.status.displayName)
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    if let count = item.commentCount, count > 0 {
                        Label("\(count)", systemImage: "bubble.left")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 8)
    }
}

// MARK: - macOS Sidebar Row

#if os(macOS)
private struct SidebarRow: View {
    let item: FeedbackItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: item.type == .bug ? "ant.circle.fill" : "lightbulb.fill")
                    .foregroundColor(item.type == .bug ? .red : .orange)
                Text(item.title)
                    .lineLimit(1)
            }
            HStack(spacing: 12) {
                Label("\(item.votes)", systemImage: "arrow.up")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let count = item.commentCount, count > 0 {
                    Label("\(count)", systemImage: "bubble.left")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(item.status.displayName)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - macOS Detail Pane

private struct DetailPane: View {
    let item: FeedbackItem
    @ObservedObject var viewModel: FeedbackViewModel
    @State private var detailedItem: FeedbackItem?
    @State private var commentText = ""

    var currentItem: FeedbackItem { detailedItem ?? item }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(currentItem.type.displayName, systemImage: currentItem.type.icon)
                            .font(.subheadline)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(currentItem.type == .bug ? Color.red.opacity(0.1) : Color.orange.opacity(0.1))
                            .cornerRadius(6)

                        StatusBadge(status: currentItem.status)

                        Spacer()

                        Button(action: {
                            Task {
                                await viewModel.toggleVote(for: currentItem)
                                detailedItem = await viewModel.fetchFeedbackDetail(issueNumber: item.id)
                            }
                        }) {
                            HStack {
                                Image(systemName: currentItem.hasVoted ? "hand.thumbsup.fill" : "hand.thumbsup")
                                Text("\(currentItem.votes)")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(currentItem.hasVoted ? Color.accentColor : Color.accentColor.opacity(0.1))
                            .foregroundColor(currentItem.hasVoted ? .white : .accentColor)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }

                    Text(currentItem.title)
                        .font(.title)
                        .fontWeight(.bold)

                    if let description = currentItem.description, !description.isEmpty {
                        Text(description)
                            .foregroundColor(.secondary)
                    }
                }
                .padding()
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(12)

                // Comments
                VStack(alignment: .leading, spacing: 12) {
                    Text("Comments (\(currentItem.comments?.count ?? 0))")
                        .font(.headline)

                    if let comments = currentItem.comments, !comments.isEmpty {
                        ForEach(comments) { comment in
                            CommentRow(comment: comment)
                        }
                    } else {
                        Text("No comments yet")
                            .foregroundColor(.secondary)
                            .italic()
                    }
                }

                // Add Comment
                VStack(alignment: .leading, spacing: 8) {
                    Text("Add Comment")
                        .font(.headline)

                    TextEditor(text: $commentText)
                        .frame(height: 80)
                        .padding(8)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)

                    HStack {
                        Spacer()
                        Button("Post Comment") {
                            Task {
                                _ = await viewModel.addComment(to: currentItem, comment: commentText)
                                commentText = ""
                                detailedItem = await viewModel.fetchFeedbackDetail(issueNumber: item.id)
                            }
                        }
                        .disabled(commentText.isEmpty)
                    }
                }
            }
            .padding()
        }
        .onAppear {
            Task { detailedItem = await viewModel.fetchFeedbackDetail(issueNumber: item.id) }
        }
        .onChange(of: item) { _, newItem in
            Task { detailedItem = await viewModel.fetchFeedbackDetail(issueNumber: newItem.id) }
        }
    }
}
#endif

// MARK: - Preview

struct IndieFeedbackView_Previews: PreviewProvider {
    static var previews: some View {
        IndieFeedbackView(workerURL: "https://example.workers.dev")
    }
}
