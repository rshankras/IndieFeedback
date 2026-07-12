//
//  MacOSExampleApp.swift
//  MacOSExample
//
//  Created by Ravi Shankar on 31/12/25.
//

import SwiftUI
import IndieFeedback

@main
struct MacOSExampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            // "Send Feedback…" in the Help menu — where Mac users expect it.
            // ContentView's .shakeToFeedback provides the presenting sheet.
            FeedbackCommands()
        }
    }
}
