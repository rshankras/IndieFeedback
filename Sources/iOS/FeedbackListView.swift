//
//  FeedbackListView.swift
//  IndieFeedback
//
//  Created by Ravi Shankar on 13/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import SwiftUI

struct FeedbackListView: View {
    @StateObject private var viewModel = FeedbackViewModel()
    @AppStorage("hasVisitedWishlist") private var hasVisitedWishlist = false

    @State private var showingAddFeedbackSheet = false
    @State private var selectedStatus: FeedbackStatus? = nil
    @State private var showingDetailFor: FeedbackItem? = nil
    @State private var selectedTypeFilter: FeedbackTypeFilter = .all
    @State private var searchText = ""

    enum FeedbackTypeFilter: String, CaseIterable {
        case all = "All"
        case bugs = "Bugs"
        case features = "Features"

        var icon: String {
            switch self {
            case .all: return "list.bullet"
            case .bugs: return "ant.circle.fill"
            case .features: return "lightbulb.fill"
            }
        }
    }

    var filteredItems: [FeedbackItem] {
        var items: [FeedbackItem]

        // Filter by type
        switch selectedTypeFilter {
        case .all:
            items = viewModel.feedbackItems
        case .bugs:
            items = viewModel.feedbackItems.filter { $0.type == .bug }
        case .features:
            items = viewModel.feedbackItems.filter { $0.type == .feature }
        }

        // Filter by search text
        if !searchText.isEmpty {
            items = items.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                ($0.description?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }

        return items
    }

    var emptyStateTitle: String {
        switch selectedTypeFilter {
        case .all:
            return "No feedback yet"
        case .bugs:
            return "No bugs reported"
        case .features:
            return "No features requested"
        }
    }

    var emptyStateMessage: String {
        switch selectedTypeFilter {
        case .all:
            return "Be the first to suggest an improvement or report a bug!"
        case .bugs:
            return "No bugs reported yet. Switch to 'All' or 'Features' to see more."
        case .features:
            return "No feature requests yet. Switch to 'All' or 'Bugs' to see more."
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                if viewModel.isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .gray))
                        .scaleEffect(2)
                } else if let errorMessage = viewModel.errorMessage {
                    ErrorView(message: errorMessage) {
                        Task {
                            await viewModel.fetchFeedback(status: selectedStatus)
                        }
                    }
                } else {
                    feedbackList
                }
            }
            .navigationTitle("Feedback")
            .searchable(text: $searchText, prompt: "Search feedback")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    addButton
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    filterMenu
                }
                #else
                ToolbarItem(placement: .primaryAction) {
                    addButton
                }
                ToolbarItem(placement: .automatic) {
                    filterMenu
                }
                #endif
            }
        }
        #if os(iOS)
        .navigationViewStyle(StackNavigationViewStyle())
        #endif
        .onAppear {
            if !hasVisitedWishlist {
                hasVisitedWishlist = true
            }
            if viewModel.feedbackItems.isEmpty {
                Task {
                    await viewModel.fetchFeedback()
                }
            }
        }
        .sheet(isPresented: $showingAddFeedbackSheet) {
            AddFeedbackView(viewModel: viewModel)
        }
        .sheet(item: $showingDetailFor) { item in
            FeedbackDetailView(feedbackItem: item, viewModel: viewModel)
        }
    }

    private var addButton: some View {
        Button(action: {
            showingAddFeedbackSheet = true
        }) {
            HStack(spacing: 4) {
                Image(systemName: "plus.circle.fill")
                Text("Add")
                    .fontWeight(.medium)
            }
            .foregroundColor(Color.accentColor)
        }
    }

    private var filterMenu: some View {
        Menu {
            Button("All") {
                selectedStatus = nil
                viewModel.filterByStatus(nil)
            }
            ForEach(FeedbackStatus.allCases, id: \.self) { status in
                Button(action: {
                    selectedStatus = status
                    viewModel.filterByStatus(status)
                }) {
                    Label(status.displayName, systemImage: status.icon)
                }
            }
        } label: {
            Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                .foregroundColor(Color.accentColor)
        }
    }

    private var feedbackList: some View {
        VStack(spacing: 0) {
            // Type Filter Segmented Control
            Picker("Filter", selection: $selectedTypeFilter) {
                ForEach(FeedbackTypeFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding()

            List {
                // Header Section
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Suggest Features & Report Bugs")
                            .font(.headline)
                            .foregroundColor(Color.accentColor)
                        Text("Help us improve! Vote on existing feedback or add your own.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }

                // Feedback Items (filtered)
                Section {
                    if filteredItems.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: selectedTypeFilter.icon)
                                .font(.system(size: 40))
                                .foregroundColor(.secondary)

                            Text(emptyStateTitle)
                                .font(.headline)
                                .foregroundColor(.secondary)

                            Text(emptyStateMessage)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(filteredItems) { item in
                            FeedbackRow(item: item, viewModel: viewModel)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    showingDetailFor = item
                                }
                        }
                    }
                }
            }
            .refreshable {
                await viewModel.refreshFeedback()
            }
        }
    }
}

// MARK: - Feedback Row

struct FeedbackRow: View {
    let item: FeedbackItem
    @ObservedObject var viewModel: FeedbackViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // Vote button (left side)
            Button(action: {
                Task {
                    await viewModel.toggleVote(for: item)
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(item.votes)")
                        .font(.caption.bold())
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(item.hasVoted ? Color.accentColor : Color.gray)
                .clipShape(Capsule())
                .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(PlainButtonStyle())

            // Content
            VStack(alignment: .leading, spacing: 6) {
                // Title with type and status badges
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer()

                    // Type badge
                    Text(item.type.rawValue)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(item.type == .bug ? .red : Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((item.type == .bug ? Color.red : Color.accentColor).opacity(0.1))
                        .cornerRadius(4)

                    // Status badge (only if not open)
                    if item.status != .open {
                        Text(item.status.displayName.lowercased())
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(statusColor(for: item.status))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(statusColor(for: item.status).opacity(0.1))
                            .cornerRadius(4)
                    }
                }

                // Description
                if let description = item.description, !description.isEmpty {
                    Text(description)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Comment count (bottom right)
                if let commentCount = item.commentCount, commentCount > 0 {
                    HStack(spacing: 4) {
                        Spacer()
                        Image(systemName: "bubble.left")
                            .font(.system(size: 12))
                        Text("\(commentCount)")
                            .font(.system(size: 13))
                    }
                    .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func statusColor(for status: FeedbackStatus) -> Color {
        switch status {
        case .open: return .gray
        case .planned: return .orange
        case .inProgress: return .blue
        case .completed: return .green
        case .released: return .purple
        case .closed: return .gray
        }
    }
}

// MARK: - Status Badge

struct StatusBadge: View {
    let status: FeedbackStatus

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon)
                .font(.caption2)
            Text(status.displayName)
                .font(.caption)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(badgeColor.opacity(0.2))
        .foregroundColor(badgeColor)
        .cornerRadius(8)
    }

    private var badgeColor: Color {
        switch status {
        case .open: return .gray
        case .planned: return .yellow
        case .inProgress: return .blue
        case .completed: return .green
        case .released: return .purple
        case .closed: return .gray
        }
    }
}

// MARK: - Error View

struct ErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 50))
                .foregroundColor(.orange)

            Text("Oops!")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Button(action: retry) {
                Text("Try Again")
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .cornerRadius(10)
            }
        }
        .padding()
    }
}

// MARK: - Preview

struct FeedbackListView_Previews: PreviewProvider {
    static var previews: some View {
        FeedbackListView()
    }
}
