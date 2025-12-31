//
//  FeedbackButton.swift
//  IndieFeedback
//
//  A floating feedback button that can be placed anywhere in your app.
//
//  Usage:
//  ```swift
//  ZStack(alignment: .bottomTrailing) {
//      YourMainContent()
//      FeedbackButton(workerURL: "https://your-worker.workers.dev")
//          .padding()
//  }
//  ```
//

import SwiftUI

/// A floating button that presents the feedback form when tapped.
///
/// Place this button anywhere in your view hierarchy. It's commonly used
/// in a ZStack overlay positioned in a corner of the screen.
///
/// Example:
/// ```swift
/// ZStack(alignment: .bottomTrailing) {
///     MainContent()
///     FeedbackButton(workerURL: "https://your-worker.workers.dev")
///         .padding()
/// }
/// ```
///
/// Customization:
/// ```swift
/// FeedbackButton(
///     workerURL: "https://your-worker.workers.dev",
///     style: .expanded,    // .compact, .expanded, or .labeled("Feedback")
///     tint: .blue
/// )
/// ```
public struct FeedbackButton: View {
    @Environment(\.feedbackTheme) private var theme

    let workerURL: String
    let appName: String?
    let style: ButtonStyle
    let customTint: Color?

    @State private var showingFeedback = false
    @State private var isHovered = false

    public enum ButtonStyle {
        case compact           // Just the icon
        case expanded          // Icon with animation on hover
        case labeled(String)   // Icon with custom label
    }

    private var effectiveTint: Color {
        customTint ?? theme.accentColor
    }

    /// Creates a floating feedback button.
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL
    ///   - appName: Optional app name for Keychain storage
    ///   - style: Button style (.compact, .expanded, or .labeled("Text"))
    ///   - tint: Button color (defaults to theme accent color)
    public init(
        workerURL: String,
        appName: String? = nil,
        style: ButtonStyle = .compact,
        tint: Color? = nil
    ) {
        self.workerURL = workerURL
        self.appName = appName
        self.style = style
        self.customTint = tint
    }

    public var body: some View {
        Button(action: {
            showingFeedback = true
        }) {
            buttonContent
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.2)) {
                isHovered = hovering
            }
        }
        #endif
        .sheet(isPresented: $showingFeedback) {
            feedbackSheet
        }
    }

    @ViewBuilder
    private var buttonContent: some View {
        HStack(spacing: 8) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 18, weight: .medium))

            if shouldShowLabel {
                Text(labelText)
                    .font(.system(size: 14, weight: .medium))
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, shouldShowLabel ? 16 : 14)
        .padding(.vertical, 14)
        .background(
            Capsule()
                .fill(effectiveTint)
                .shadow(color: theme.showShadows ? effectiveTint.opacity(0.3) : .clear, radius: 8, x: 0, y: 4)
        )
        .scaleEffect(isHovered ? 1.05 : 1.0)
    }

    private var shouldShowLabel: Bool {
        switch style {
        case .compact:
            return false
        case .expanded:
            return isHovered
        case .labeled:
            return true
        }
    }

    private var labelText: String {
        switch style {
        case .compact, .expanded:
            return "Feedback"
        case .labeled(let text):
            return text
        }
    }

    @ViewBuilder
    private var feedbackSheet: some View {
        #if os(iOS)
        AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL))
        #else
        AddFeedbackView(viewModel: FeedbackViewModel(workerURL: workerURL))
            .frame(minWidth: 400, minHeight: 350)
        #endif
    }
}

// MARK: - Convenience View Modifier

/// A view modifier that adds a floating feedback button overlay.
struct FeedbackButtonOverlayModifier: ViewModifier {
    let workerURL: String
    let appName: String?
    let alignment: Alignment
    let padding: CGFloat
    let style: FeedbackButton.ButtonStyle
    let tint: Color?

    func body(content: Content) -> some View {
        content.overlay(alignment: alignment) {
            FeedbackButton(
                workerURL: workerURL,
                appName: appName,
                style: style,
                tint: tint
            )
            .padding(padding)
        }
    }
}

public extension View {
    /// Adds a floating feedback button overlay to your view.
    ///
    /// Example:
    /// ```swift
    /// TabView { ... }
    ///     .feedbackButton(
    ///         workerURL: "https://your-worker.workers.dev",
    ///         alignment: .bottomTrailing
    ///     )
    /// ```
    ///
    /// - Parameters:
    ///   - workerURL: Your Cloudflare Worker URL
    ///   - appName: Optional app name for Keychain storage
    ///   - alignment: Where to position the button (default: .bottomTrailing)
    ///   - padding: Padding from the edge (default: 16)
    ///   - style: Button style (default: .compact)
    ///   - tint: Button color (default: theme accent color)
    func feedbackButton(
        workerURL: String,
        appName: String? = nil,
        alignment: Alignment = .bottomTrailing,
        padding: CGFloat = 16,
        style: FeedbackButton.ButtonStyle = .compact,
        tint: Color? = nil
    ) -> some View {
        self.modifier(FeedbackButtonOverlayModifier(
            workerURL: workerURL,
            appName: appName,
            alignment: alignment,
            padding: padding,
            style: style,
            tint: tint
        ))
    }
}

// MARK: - Preview

struct FeedbackButton_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 20) {
            FeedbackButton(workerURL: "https://example.workers.dev", style: .compact)
            FeedbackButton(workerURL: "https://example.workers.dev", style: .expanded)
            FeedbackButton(workerURL: "https://example.workers.dev", style: .labeled("Send Feedback"))
            FeedbackButton(workerURL: "https://example.workers.dev", style: .compact, tint: .orange)
        }
        .padding()
    }
}
