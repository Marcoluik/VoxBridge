import SwiftUI

extension Color {
    static let primaryBackground = Color(red: 0.95, green: 0.95, blue: 0.97)
    static let secondaryBackground = Color.white
    static let accentColor = Color(red: 0.3, green: 0.5, blue: 0.9) // A modern blue
    static let textColor = Color.black.opacity(0.85)
    static let secondaryTextColor = Color.gray.opacity(0.7)
    static let inputBackground = Color.black.opacity(0.05)
    static let borderColor = Color.gray.opacity(0.2)
    static let highlightBackground = Color(red: 1.0, green: 0.98, blue: 0.7) // Soft yellow
    static let errorColor = Color(red: 0.95, green: 0.23, blue: 0.23) // Modern red
}

extension Font {
    static let largeTitle = Font.system(size: 34, weight: .bold, design: .rounded)
    static let title1 = Font.system(size: 28, weight: .bold, design: .rounded)
    static let title2 = Font.system(size: 22, weight: .semibold, design: .rounded)
    static let title3 = Font.system(size: 20, weight: .semibold, design: .rounded)
    static let headline = Font.system(size: 17, weight: .semibold)
    static let bodyText = Font.system(size: 17, weight: .regular)
    static let subheadline = Font.system(size: 15, weight: .regular)
    static let caption = Font.system(size: 12, weight: .regular)
    static let footNote = Font.system(size: 10, weight: .regular)
}