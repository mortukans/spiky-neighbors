import SwiftUI

/// The wooden name sign on the top edge of a panel or the Garden Path header: plank, two gold nails, white title.
struct WoodSign: View {
    let title: String
    var fontSize: CGFloat?

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            nail
            Text(title)
                .font(theme.font(.display, size: fontSize ?? theme.typeSize("h2")))
                .foregroundStyle(theme.paint("white"))
                .shadow(color: theme.paint("woodDark").opacity(0.8), radius: 0, x: 0, y: 2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            nail
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            shape.fill(LinearGradient(
                colors: [theme.paint("wood").opacity(0.85), theme.paint("wood")],
                startPoint: .top, endPoint: .bottom))
        )
        .background(shape.fill(theme.paint("woodDark")).offset(y: 5))
        .padding(.bottom, 5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var nail: some View {
        Circle()
            .fill(theme.paint("honey"))
            .overlay(Circle().fill(theme.paint("honeyHi")).padding(2).offset(x: -1, y: -1))
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
    }
}

/// Paper panel, radius 30, white inner edge, paper-edge lip, a wooden sign on the top edge and optionally a
/// character looking over it. Used by every overlay of the loop (pause, win, fail, how to play, twist card).
struct SpikyPanel<Content: View>: View {
    let title: String?
    /// Sprite asset that looks over the top edge, for example "hog_bramble_worried".
    var topper: String?
    var topperHeight: CGFloat = 120
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.corner("panel"), style: .continuous)
        VStack(spacing: 0) {
            if let topper = topper {
                Image(topper)
                    .resizable()
                    .scaledToFit()
                    .frame(height: topperHeight)
                    .padding(.bottom, title == nil ? -26 : -topperHeight * 0.32)
                    .accessibilityHidden(true)
                    .zIndex(0)
            }
            VStack(spacing: theme.space("m")) {
                content()
            }
            .foregroundStyle(theme.paint("ink"))
            .padding(.horizontal, 20)
            .padding(.top, title == nil ? 24 : 44)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity)
            .background(shape.fill(theme.paint("paper")))
            .overlay(shape.inset(by: 3).stroke(theme.paint("white"), lineWidth: 3))
            .background(shape.fill(theme.paint("paperEdge")).offset(y: 7))
            .padding(.bottom, 7)
            .overlay(alignment: .top) {
                if let title = title {
                    WoodSign(title: title)
                        .padding(.horizontal, 24)
                        .offset(y: -28)
                }
            }
            .padding(.top, title == nil ? 0 : 28)
            .zIndex(1)
        }
        .frame(maxWidth: 420)
    }
}

/// Centres an overlay's panel and lets it scroll when Dynamic Type makes it taller than the screen.
/// Keeps clear of the Dynamic Island and the home bar.
struct SpikyOverlayContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { space in
            ScrollView(.vertical, showsIndicators: false) {
                content()
                    .padding(.horizontal, theme.space("screen"))
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The scene picture behind a screen. Full bleed, under the safe areas, hidden from VoiceOver.
struct SceneBackground: View {
    /// Asset name, for example "scene_grandma".
    let asset: String
    var dim: Double = 0

    var body: some View {
        GeometryReader { space in
            Image(asset)
                .resizable()
                .scaledToFill()
                .frame(width: space.size.width, height: space.size.height)
                .clipped()
                .overlay(Color.black.opacity(dim))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// White-cream speech bubble with a small tail. `tail` is the edge the tail points out of.
struct SpeechBubble: View {
    let text: String
    var title: String?
    var tail: Edge = .bottom

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 4) {
            if let title = title {
                Text(title)
                    .font(theme.font(.display, size: theme.typeSize("h2")))
                    .accessibilityAddTraits(.isHeader)
            }
            Text(text)
                .font(theme.font(.body, size: theme.typeSize("body") + 2))
        }
        .foregroundStyle(theme.paint("ink"))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: theme.corner("card") + 4, style: .continuous)
                .fill(theme.paint("paper"))
        )
        .background(
            RoundedRectangle(cornerRadius: theme.corner("card") + 4, style: .continuous)
                .fill(theme.paint("paperEdge"))
                .offset(y: 4)
        )
        .overlay(alignment: tail == .bottom ? .bottom : .top) {
            BubbleTail()
                .fill(theme.paint("paper"))
                .frame(width: 26, height: 14)
                .rotationEffect(.degrees(tail == .bottom ? 0 : 180))
                .offset(y: tail == .bottom ? 13 : -13)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
