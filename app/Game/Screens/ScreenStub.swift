import SwiftUI

/// Placeholder layout for screens that are not built yet: a title, a short line and the buttons.
/// A finished screen stops using it. Overlays get a card, screens fill the space.
struct ScreenStub<Content: View>: View {
    @Environment(\.theme) private var theme

    private let title: String
    private let isOverlay: Bool
    private let content: () -> Content

    init(_ title: String, isOverlay: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.isOverlay = isOverlay
        self.content = content
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(theme.font(.display, size: isOverlay ? 28 : 34))
                .foregroundStyle(theme.color(.text))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .font(theme.font(.bodyBold, size: 17))
        .foregroundStyle(theme.color(.text))
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 52))
        .padding(24)
        .frame(maxWidth: isOverlay ? 380 : CGFloat.infinity, maxHeight: isOverlay ? nil : CGFloat.infinity)
        .background {
            if isOverlay {
                RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.color(.card))
            }
        }
        .padding(isOverlay ? 20 : 0)
    }
}
