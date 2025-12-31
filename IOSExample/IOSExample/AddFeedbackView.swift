//
//  AddFeedbackView.swift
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

struct AddFeedbackView: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: FeedbackViewModel

    @State private var feedbackType: FeedbackType = .bug
    @State private var title = ""
    @State private var description = ""
    @State private var isSubmitting = false
    @State private var showingAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""

    @FocusState private var isTitleFocused: Bool

    var body: some View {
        NavigationView {
            Form {
                // Type Selection
                Section(header: Text("Type")) {
                    Picker("Type", selection: $feedbackType) {
                        ForEach(FeedbackType.allCases, id: \.self) { type in
                            Label(type.displayName, systemImage: type.icon)
                                .tag(type)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                }

                // Title
                Section(header: Text("Title")) {
                    TextField("Brief summary", text: $title)
                        .focused($isTitleFocused)
                        .accessibilityIdentifier("FeedbackTitle")
                }

                // Description
                Section(header: Text("Description (Optional)")) {
                    TextEditor(text: $description)
                        .frame(height: 120)
                        .accessibilityIdentifier("FeedbackDescription")
                }

                // Tips Section
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        if feedbackType == .bug {
                            Label("Describe what went wrong and when", systemImage: "lightbulb")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            Label("Explain what you'd like to see added", systemImage: "lightbulb")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Add \(feedbackType.displayName)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .navigationBarLeading) {
                    cancelButton
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    submitButton
                }
                #else
                ToolbarItem(placement: .cancellationAction) {
                    cancelButton
                }
                ToolbarItem(placement: .confirmationAction) {
                    submitButton
                }
                #endif
            }
            .alert(alertTitle, isPresented: $showingAlert) {
                Button("OK") {
                    if alertTitle == "Success" {
                        dismiss()
                    }
                }
            } message: {
                Text(alertMessage)
            }
            .overlay {
                if isSubmitting {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()

                        VStack(spacing: 16) {
                            ProgressView()
                                .scaleEffect(1.5)
                            Text("Submitting...")
                                .font(.headline)
                                .foregroundColor(.white)
                        }
                        .padding(24)
                        #if os(iOS)
                        .background(Color(UIColor.systemBackground))
                        #else
                        .background(Color(NSColor.windowBackgroundColor))
                        #endif
                        .cornerRadius(12)
                        .shadow(radius: 10)
                    }
                }
            }
        }
        .onAppear {
            isTitleFocused = true
        }
    }

    private var cancelButton: some View {
        Button("Cancel") {
            dismiss()
        }
        .foregroundColor(Color.accentColor)
    }

    private var submitButton: some View {
        Button("Submit") {
            submitFeedback()
        }
        .fontWeight(.semibold)
        .foregroundColor(Color.accentColor)
        .disabled(title.isEmpty || isSubmitting)
        .accessibilityIdentifier("SubmitFeedbackButton")
    }

    private func submitFeedback() {
        // Validate
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alertTitle = "Validation Error"
            alertMessage = "Please enter a title for your feedback."
            showingAlert = true
            return
        }

        isSubmitting = true

        Task {
            print("📝 [AddFeedback] Submitting feedback: \(title) (type: \(feedbackType.rawValue))")

            let result = await viewModel.submitFeedback(
                type: feedbackType,
                title: title,
                description: description.isEmpty ? title : description
            )

            switch result {
            case .success(let issueNumber):
                print("✅ [AddFeedback] Submission successful! Issue #\(issueNumber)")

                await MainActor.run {
                    isSubmitting = false
                    alertTitle = "Success"
                    alertMessage = "Thank you! Your feedback has been submitted."
                    showingAlert = true
                }

                // Wait briefly for GitHub to index the new issue (1 second)
                // This happens while user reads the success message
                try? await Task.sleep(nanoseconds: 1_000_000_000)

                // Refresh the list after the delay
                print("🔄 [AddFeedback] Refreshing feedback list...")
                await viewModel.refreshFeedback()
                print("✅ [AddFeedback] Refresh complete")

            case .failure(let error):
                print("❌ [AddFeedback] Submission failed: \(error)")

                await MainActor.run {
                    isSubmitting = false
                    alertTitle = "Error"
                    if let feedbackError = error as? FeedbackError {
                        alertMessage = feedbackError.localizedDescription
                    } else {
                        alertMessage = "Failed to submit feedback. Please try again."
                    }
                    showingAlert = true
                }
            }
        }
    }
}

// MARK: - Preview

struct AddFeedbackView_Previews: PreviewProvider {
    static var previews: some View {
        AddFeedbackView(viewModel: FeedbackViewModel())
    }
}
