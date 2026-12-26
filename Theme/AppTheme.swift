import SwiftUI

enum AppTheme {
    // Màu chủ đạo: Xanh dương đậm & Điểm nhấn xanh ngọc
    static let primaryBlue = Color(hex: "0A4D9C")
    static let vibrantBlue = Color(hex: "1D63DC")
    static let accentTeal = Color(hex: "00B8A9")
    static let dangerRed = Color(hex: "DC2626")
    static let warningAmber = Color(hex: "D97706")
    static let successGreen = Color(hex: "059669")

    static let backgroundLight = Color(hex: "F4F6FA")
    static let backgroundDark = Color(hex: "0B1120")

    static let cardLight = Color.white
    static let cardDark = Color(hex: "151E32")

    static let subtleBorderLight = Color(hex: "E2E8F0")
    static let subtleBorderDark = Color(hex: "25324B")

    static func background(for scheme: ColorScheme) -> Color {
        scheme == .dark ? backgroundDark : backgroundLight
    }

    static func cardBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? cardDark : cardLight
    }

    static func border(for scheme: ColorScheme) -> Color {
        scheme == .dark ? subtleBorderDark : subtleBorderLight
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

struct FlatCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(AppTheme.cardBackground(for: colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AppTheme.border(for: colorScheme), lineWidth: 1)
            )
    }
}

extension View {
    func flatCard(cornerRadius: CGFloat = 16, padding: CGFloat = 16) -> some View {
        modifier(FlatCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
