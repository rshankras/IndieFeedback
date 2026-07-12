//
//  ContentView.swift
//  IOSExample
//
//  Created by Ravi Shankar on 31/12/25.
//

import SwiftUI
import IndieFeedback

struct ContentView: View {
    private let workerURL = "https://your-app-feedback.your-subdomain.workers.dev"

    var body: some View {
        // The main feedback view
        IndieFeedbackView(
            workerURL: workerURL,
            appName: "IOSExample"
        )
        // Shake device to quickly submit feedback
        .shakeToFeedback(workerURL: workerURL)
        // Floating button in bottom-right corner
        .feedbackButton(
            workerURL: workerURL,
            alignment: .bottomTrailing,
            padding: 20
        )
        // Smart prompt after 3 sessions. For better conversion, ask right
        // after a positive moment instead:
        //   FeedbackEvents.record("task-done") where the user succeeds, and
        //   trigger: .afterEvents("task-done", count: 3)
        .feedbackPrompt(
            workerURL: workerURL,
            trigger: .afterSessions(3),
            cooldown: .days(7),
            title: "Enjoying the app?",
            message: "We'd love to hear your feedback!"
        )
        // Celebrates when feedback this user voted for ships
        .feedbackShippedToast(workerURL: workerURL)
    }
}

#Preview {
    ContentView()
}
