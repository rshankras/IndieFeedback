//
//  AddFeedbackView.swift
//  IndieFeedback
//
//  One-box feedback composer:
//  - Single "What's on your mind?" field — the title is derived from the
//    first line, so users never fill in a form schema.
//  - The type (bug/idea) is inferred from the text and shown as tappable
//    chips the user can override.
//  - While typing, similar existing feedback appears with a "vote instead"
//    action (duplicate detection).
//  - Success shows the created item, not a dead-end alert.
//
//  Created by Ravi Shankar on 13/10/25.
//  Copyright © 2025 Ravi Shankar. All rights reserved.
//

import SwiftUI

struct AddFeedbackView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.feedbackTheme) private var theme
    @ObservedObject var viewModel: FeedbackViewModel

    @State private var message = ""
    @State private var manualType: FeedbackType?
    @State private var similarItems: [FeedbackItem] = []
    @State private var isSubmitting = false
    @State private var submittedTitle: String?
    @State private var errorMessage: String?

    @FocusState private var isMessageFocused: Bool

    private var inferredType: FeedbackType {
        manualType ?? .infer(from: message)
    }

    /// First line of the message, capped for a readable issue title.
    /// The full message always travels in the description, so nothing is lost.
    private var derivedTitle: String {
        let firstLine = message
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .first ?? ""
        guard firstLine.count > 80 else { return firstLine }
        return String(firstLine.prefix(77)) + "…"
    }

    var body: some View {
        NavigationView {
            Group {
                if let title = submittedTitle {
                    FeedbackSuccessView(title: title, type: inferredType, theme: theme) {
                        dismiss()
                    }
                } else {
                    composeForm
                }
            }
            .navigationTitle(submittedTitle == nil ? "Send Feedback" : "")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if submittedTitle == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .foregroundColor(theme.accentColor)
                    }
                }
            }
            .alert("Couldn't Send", isPresented: .init(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .onAppear { isMessageFocused = true }
    }

    // MARK: - Compose

    private var composeForm: some View {
        Form {
            Section {
                messageEditor
                TypeChipsRow(inferredType: inferredType, isAutoDetected: manualType == nil && !message.isEmpty, theme: theme) { type in
                    manualType = type
                }
            } footer: {
                Text("The first line becomes the title. Posts are public: anyone can read and vote on them. Don't include personal or health details. Abusive posts are removed.")
                    .font(.caption2)
                    .foregroundColor(theme.secondaryTextColor)
            }

            if !similarItems.isEmpty {
                Section("Already suggested — vote instead?") {
                    ForEach(similarItems) { item in
                        SimilarFeedbackRow(item: item, viewModel: viewModel, theme: theme)
                    }
                }
            }

            Section {
                Button(action: submit) {
                    HStack {
                        Spacer()
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Send Feedback", systemImage: "paperplane.fill")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accentColor)
                .disabled(derivedTitle.isEmpty || isSubmitting)
                .accessibilityIdentifier("SubmitFeedbackButton")
            }
            .listRowBackground(Color.clear)
        }
        .task(id: message) {
            await searchForSimilar()
        }
    }

    private var messageEditor: some View {
        ZStack(alignment: .topLeading) {
            if message.isEmpty {
                Text("What's on your mind? A bug, an idea — anything.")
                    .foregroundColor(theme.secondaryTextColor)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $message)
                .frame(minHeight: 120)
                .focused($isMessageFocused)
                .accessibilityIdentifier("FeedbackMessage")
        }
    }

    // MARK: - Actions

    /// Debounced duplicate search — .task(id:) cancels the previous
    /// lookup on every keystroke, so only the pause fires a request.
    private func searchForSimilar() async {
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard !Task.isCancelled else { return }

        let query = derivedTitle
        guard query.count >= 4 else {
            similarItems = []
            return
        }

        let results = await viewModel.searchFeedback(query: query)
        if !Task.isCancelled {
            similarItems = Array(results.prefix(3))
        }
    }

    private func submit() {
        let title = derivedTitle
        guard !title.isEmpty else { return }

        isSubmitting = true

        Task {
            let result = await viewModel.submitFeedback(
                type: inferredType,
                title: title,
                description: message
            )

            await MainActor.run {
                isSubmitting = false
                switch result {
                case .success:
                    withAnimation { submittedTitle = title }
                case .failure(let error):
                    if let feedbackError = error as? FeedbackError {
                        errorMessage = feedbackError.localizedDescription
                    } else {
                        errorMessage = "Failed to submit feedback. Please try again."
                    }
                }
            }

            // Refresh the board behind the success screen (short delay
            // lets GitHub index the new issue)
            if case .success = result {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await viewModel.refreshFeedback()
            }
        }
    }
}

// MARK: - Type Chips

struct TypeChipsRow: View {
    let inferredType: FeedbackType
    let isAutoDetected: Bool
    let theme: FeedbackTheme
    let onSelect: (FeedbackType) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(FeedbackType.allCases, id: \.self) { type in
                TypeChip(type: type, isSelected: inferredType == type, theme: theme) {
                    onSelect(type)
                }
            }
            if isAutoDetected {
                Text("auto-detected")
                    .font(.caption2)
                    .foregroundColor(theme.secondaryTextColor)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }
}

struct TypeChip: View {
    let type: FeedbackType
    let isSelected: Bool
    let theme: FeedbackTheme
    let action: () -> Void

    var body: some View {
        let background = isSelected ? theme.accentColor.opacity(0.15) : Color.secondary.opacity(0.08)
        let foreground = isSelected ? theme.accentColor : theme.secondaryTextColor

        Button(action: action) {
            Label(type.displayName, systemImage: type.icon)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(background)
                .foregroundColor(foreground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Similar Feedback Row

struct SimilarFeedbackRow: View {
    let item: FeedbackItem
    @ObservedObject var viewModel: FeedbackViewModel
    let theme: FeedbackTheme

    @State private var hasVoted: Bool
    @State private var votes: Int

    init(item: FeedbackItem, viewModel: FeedbackViewModel, theme: FeedbackTheme) {
        self.item = item
        self.viewModel = viewModel
        self.theme = theme
        _hasVoted = State(initialValue: item.hasVoted)
        _votes = State(initialValue: item.votes)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.type.icon)
                .foregroundColor(theme.color(for: item.type))
                .font(.caption)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(theme.captionFont)
                    .foregroundColor(theme.textColor)
                    .lineLimit(2)
                Text("\(votes) vote\(votes == 1 ? "" : "s") · \(item.status.displayName)")
                    .font(.caption2)
                    .foregroundColor(theme.secondaryTextColor)
            }

            Spacer()

            Button {
                Task {
                    if let result = await viewModel.toggleVote(for: item) {
                        hasVoted = result.voted
                        votes = result.voteCount
                    }
                }
            } label: {
                Label(hasVoted ? "Voted" : "Vote", systemImage: hasVoted ? "checkmark" : "arrow.up")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(hasVoted ? .green : theme.accentColor)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Success View

struct FeedbackSuccessView: View {
    let title: String
    let type: FeedbackType
    let theme: FeedbackTheme
    let onDone: () -> Void

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundColor(.green)
                .scaleEffect(appeared ? 1 : 0.4)
                .animation(.spring(response: 0.4, dampingFraction: 0.6), value: appeared)

            VStack(spacing: 8) {
                Text("Thanks! Your feedback is live.")
                    .font(theme.titleFont)
                    .foregroundColor(theme.textColor)
                Text("Others can now see it and vote on it.")
                    .font(theme.captionFont)
                    .foregroundColor(theme.secondaryTextColor)
            }

            HStack(spacing: 10) {
                Image(systemName: type.icon)
                    .foregroundColor(theme.color(for: type))
                Text(title)
                    .font(theme.bodyFont)
                    .foregroundColor(theme.textColor)
                    .lineLimit(2)
                Spacer()
                Text("Open")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.1))
                    .clipShape(Capsule())
                    .foregroundColor(theme.secondaryTextColor)
            }
            .padding()
            .background(theme.cardBackground)
            .cornerRadius(theme.cornerRadius)
            .padding(.horizontal)

            Button(action: onDone) {
                Text("Done")
                    .fontWeight(.semibold)
                    .frame(maxWidth: 200)
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accentColor)

            Spacer()
        }
        .padding()
        .onAppear { appeared = true }
    }
}

// MARK: - Preview

struct AddFeedbackView_Previews: PreviewProvider {
    static var previews: some View {
        AddFeedbackView(viewModel: FeedbackViewModel())
    }
}
