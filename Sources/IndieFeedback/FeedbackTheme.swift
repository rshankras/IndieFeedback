//
//  FeedbackTheme.swift
//  IndieFeedback
//
//  A theming system for customizing the appearance of feedback views.
//
//  Usage:
//  ```swift
//  let theme = FeedbackTheme(
//      accentColor: .blue,
//      bugColor: .red,
//      featureColor: .orange
//  )
//
//  IndieFeedbackView(workerURL: "...")
//      .feedbackTheme(theme)
//  ```
//

import SwiftUI

// MARK: - Feedback Theme

/// A theme configuration for customizing the appearance of feedback views.
///
/// Create a custom theme and apply it using the `.feedbackTheme()` modifier:
/// ```swift
/// let darkTheme = FeedbackTheme(
///     accentColor: .cyan,
///     backgroundColor: Color(.systemBackground),
///     cardBackground: Color(.secondarySystemBackground),
///     bugColor: .pink,
///     featureColor: .yellow
/// )
///
/// IndieFeedbackView(workerURL: "...")
///     .feedbackTheme(darkTheme)
/// ```
public struct FeedbackTheme: Sendable {
    // MARK: - Colors

    /// Primary accent color used for buttons, links, and highlights
    public var accentColor: Color

    /// Main background color
    public var backgroundColor: Color

    /// Card/row background color
    public var cardBackground: Color

    /// Primary text color
    public var textColor: Color

    /// Secondary/muted text color
    public var secondaryTextColor: Color

    /// Color for bug report indicators
    public var bugColor: Color

    /// Color for feature request indicators
    public var featureColor: Color

    /// Color for vote buttons when voted
    public var votedColor: Color

    /// Color for vote buttons when not voted
    public var unvotedColor: Color

    // MARK: - Status Colors

    /// Color for "Open" status
    public var statusOpenColor: Color

    /// Color for "Planned" status
    public var statusPlannedColor: Color

    /// Color for "In Progress" status
    public var statusInProgressColor: Color

    /// Color for "Completed" status
    public var statusCompletedColor: Color

    /// Color for "Released" status
    public var statusReleasedColor: Color

    /// Color for "Closed" status
    public var statusClosedColor: Color

    // MARK: - Typography

    /// Font for titles
    public var titleFont: Font

    /// Font for body text
    public var bodyFont: Font

    /// Font for captions
    public var captionFont: Font

    // MARK: - Styling

    /// Corner radius for cards and buttons
    public var cornerRadius: CGFloat

    /// Whether to show shadows on cards
    public var showShadows: Bool

    // MARK: - Initializer

    /// Creates a new feedback theme with customizable properties.
    ///
    /// All parameters have sensible defaults, so you only need to specify
    /// the properties you want to customize.
    ///
    /// - Parameters:
    ///   - accentColor: Primary accent color (default: .accentColor)
    ///   - backgroundColor: Main background color (default: system background)
    ///   - cardBackground: Card background color (default: secondary system background)
    ///   - textColor: Primary text color (default: .primary)
    ///   - secondaryTextColor: Secondary text color (default: .secondary)
    ///   - bugColor: Bug indicator color (default: .red)
    ///   - featureColor: Feature indicator color (default: .orange)
    ///   - votedColor: Voted button color (default: accent color)
    ///   - unvotedColor: Unvoted button color (default: accent color with opacity)
    ///   - statusOpenColor: Open status color (default: .gray)
    ///   - statusPlannedColor: Planned status color (default: .yellow)
    ///   - statusInProgressColor: In Progress status color (default: .blue)
    ///   - statusCompletedColor: Completed status color (default: .green)
    ///   - statusReleasedColor: Released status color (default: .purple)
    ///   - statusClosedColor: Closed status color (default: .gray)
    ///   - titleFont: Font for titles (default: .headline)
    ///   - bodyFont: Font for body text (default: .body)
    ///   - captionFont: Font for captions (default: .caption)
    ///   - cornerRadius: Corner radius for cards (default: 8)
    ///   - showShadows: Whether to show shadows (default: true)
    public init(
        accentColor: Color = .accentColor,
        backgroundColor: Color? = nil,
        cardBackground: Color? = nil,
        textColor: Color = .primary,
        secondaryTextColor: Color = .secondary,
        bugColor: Color = .red,
        featureColor: Color = .orange,
        votedColor: Color? = nil,
        unvotedColor: Color? = nil,
        statusOpenColor: Color = .gray,
        statusPlannedColor: Color = .yellow,
        statusInProgressColor: Color = .blue,
        statusCompletedColor: Color = .green,
        statusReleasedColor: Color = .purple,
        statusClosedColor: Color = .gray,
        titleFont: Font = .headline,
        bodyFont: Font = .body,
        captionFont: Font = .caption,
        cornerRadius: CGFloat = 8,
        showShadows: Bool = true
    ) {
        self.accentColor = accentColor
        self.textColor = textColor
        self.secondaryTextColor = secondaryTextColor
        self.bugColor = bugColor
        self.featureColor = featureColor
        self.votedColor = votedColor ?? accentColor
        self.unvotedColor = unvotedColor ?? accentColor.opacity(0.1)
        self.statusOpenColor = statusOpenColor
        self.statusPlannedColor = statusPlannedColor
        self.statusInProgressColor = statusInProgressColor
        self.statusCompletedColor = statusCompletedColor
        self.statusReleasedColor = statusReleasedColor
        self.statusClosedColor = statusClosedColor
        self.titleFont = titleFont
        self.bodyFont = bodyFont
        self.captionFont = captionFont
        self.cornerRadius = cornerRadius
        self.showShadows = showShadows

        // Platform-specific default backgrounds
        #if os(iOS)
        self.backgroundColor = backgroundColor ?? Color(UIColor.systemBackground)
        self.cardBackground = cardBackground ?? Color(UIColor.secondarySystemBackground)
        #else
        self.backgroundColor = backgroundColor ?? Color(NSColor.windowBackgroundColor)
        self.cardBackground = cardBackground ?? Color(NSColor.controlBackgroundColor)
        #endif
    }

    // MARK: - Helper Methods

    /// Returns the color for a feedback type
    func color(for type: FeedbackType) -> Color {
        switch type {
        case .bug: return bugColor
        case .feature: return featureColor
        }
    }

    /// Returns the color for a feedback status
    func color(for status: FeedbackStatus) -> Color {
        switch status {
        case .open: return statusOpenColor
        case .planned: return statusPlannedColor
        case .inProgress: return statusInProgressColor
        case .completed: return statusCompletedColor
        case .released: return statusReleasedColor
        case .closed: return statusClosedColor
        }
    }
}

// MARK: - Default Theme

public extension FeedbackTheme {
    /// The default theme that matches system appearance
    static let `default` = FeedbackTheme()

    /// A dark theme with high contrast
    static let dark = FeedbackTheme(
        accentColor: .cyan,
        backgroundColor: Color(white: 0.1),
        cardBackground: Color(white: 0.15),
        textColor: .white,
        secondaryTextColor: Color(white: 0.6)
    )

    /// A light theme with soft colors
    static let light = FeedbackTheme(
        accentColor: .blue,
        backgroundColor: Color(white: 0.98),
        cardBackground: .white,
        textColor: .black,
        secondaryTextColor: Color(white: 0.4)
    )

    /// A colorful theme with vibrant accents
    static let vibrant = FeedbackTheme(
        accentColor: .purple,
        bugColor: .pink,
        featureColor: .yellow,
        statusInProgressColor: .cyan,
        statusCompletedColor: .mint
    )
}

// MARK: - Environment Key

private struct FeedbackThemeKey: EnvironmentKey {
    static let defaultValue: FeedbackTheme = .default
}

extension EnvironmentValues {
    var feedbackTheme: FeedbackTheme {
        get { self[FeedbackThemeKey.self] }
        set { self[FeedbackThemeKey.self] = newValue }
    }
}

// MARK: - View Modifier

struct FeedbackThemeModifier: ViewModifier {
    let theme: FeedbackTheme

    func body(content: Content) -> some View {
        content
            .environment(\.feedbackTheme, theme)
            .tint(theme.accentColor)
    }
}

public extension View {
    /// Applies a custom theme to feedback views.
    ///
    /// Example:
    /// ```swift
    /// IndieFeedbackView(workerURL: "...")
    ///     .feedbackTheme(.dark)
    ///
    /// // Or with a custom theme:
    /// let myTheme = FeedbackTheme(
    ///     accentColor: .mint,
    ///     bugColor: .pink
    /// )
    /// IndieFeedbackView(workerURL: "...")
    ///     .feedbackTheme(myTheme)
    /// ```
    func feedbackTheme(_ theme: FeedbackTheme) -> some View {
        self.modifier(FeedbackThemeModifier(theme: theme))
    }
}
