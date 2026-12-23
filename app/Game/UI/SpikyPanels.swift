import SwiftUI

/// The wooden name sign on the top edge of a panel or the Garden Path header: plank, two gold nails, white title.
struct WoodSign: View {
    let title: String
    var fontSize: CGFloat?
    /// Tighter, for a sign between two buttons in a top bar.
    var isCompact = false

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: isCompact ? 7 : 10) {
            nail
            Text(title)
                .font(theme.font(.display, size: fontSize ?? theme.typeSize("h2")))
                .foregroundStyle(theme.paint("white"))
                .shadow(color: SpikyShade.signText, radius: 0, x: 0, y: 2)
                .shadow(color: SpikyShade.signText.opacity(0.6), radius: 2.5)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            nail
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.top, isCompact ? 8 : 9)
        .padding(.bottom, isCompact ? 9 : 11)
        .background(
            shape
                .fill(LinearGradient(colors: [SpikyShade.signTop, SpikyShade.signBottom], startPoint: .top, endPoint: .bottom))
                .overlay(WoodGrain().stroke(SpikyShade.grain.opacity(0.16), lineWidth: 2).clipShape(shape))
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [SpikyShade.hex(0xFFEBC8).opacity(0.6), .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 2
                    )
                )
        )
        .background(shape.fill(SpikyShade.signLip).offset(y: 5))
        .background(shape.fill(theme.paint("scrim").opacity(0.28)).offset(y: 9).blur(radius: 5))
        .padding(.bottom, 5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var nail: some View {
        Circle()
            .fill(RadialGradient(
                colors: [SpikyShade.hex(0xFFF3C9), SpikyShade.hex(0xD9A03A), SpikyShade.hex(0x8E5C12)],
                center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 8
            ))
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }
}

/// Fine, slightly tilted lines every 9 pt.
private struct WoodGrain: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var y = rect.minY - 6
        while y < rect.maxY + 6 {
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addCurve(
                to: CGPoint(x: rect.maxX, y: y + rect.width * 0.02),
                control1: CGPoint(x: rect.minX + rect.width * 0.35, y: y + 5),
                control2: CGPoint(x: rect.minX + rect.width * 0.65, y: y - 4)
            )
            y += 9
        }
        return path
    }
}

/// The paper of a panel: light at the top, warm at the bottom, white edge, tan line, wooden lip, soft shadow.
struct SpikyPaperBackground: View {
    var radius: CGFloat = 30
    var lip: CGFloat = 8

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(theme.paint("scrim").opacity(0.3)).offset(y: lip + 8).blur(radius: 12)
            shape.fill(SpikyShade.panelLip).offset(y: lip)
            shape.fill(LinearGradient(
                colors: [SpikyShade.paperTop, theme.paint("paper"), theme.paint("paper2")],
                startPoint: .top, endPoint: .bottom
            ))
            shape.inset(by: 5).stroke(SpikyShade.panelLine, lineWidth: 2)
            shape.inset(by: 2).stroke(SpikyShade.paperTop, lineWidth: 4)
        }
        .accessibilityHidden(true)
    }
}

/// The coral close button in the corner of a panel.
struct PanelCloseButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        SpikyIconButton(systemImage: "xmark", label: label, tone: .coral, size: 46, action: action)
    }
}

/// Paper panel with a wooden sign on the top edge, optionally a character looking over it and a close button.
/// Used by every panel of the game (pause, win, fail, how to play, twist card, daily, quick game, gift, neighbor).
struct SpikyPanel<Content: View>: View {
    let title: String?
    /// Sprite asset that looks over the top edge, for example "hog_bramble_worried".
    var topper: String?
    var topperHeight: CGFloat = 120
    var spacing: CGFloat?
    var onClose: (() -> Void)?
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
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
            VStack(spacing: spacing ?? theme.space("m")) {
                content()
            }
            .foregroundStyle(theme.paint("ink"))
            .padding(.horizontal, 20)
            .padding(.top, title == nil ? 24 : 40)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
            .background(SpikyPaperBackground(radius: theme.corner("panel")))
            .padding(.bottom, 8)
            .overlay(alignment: .top) {
                if let title = title {
                    WoodSign(title: title)
                        .padding(.horizontal, onClose == nil ? 24 : 50)
                        .offset(y: -26)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let onClose = onClose {
                    PanelCloseButton(label: GameText.shared("common.close"), action: onClose)
                        .offset(x: 6, y: -16)
                }
            }
            .padding(.top, title == nil ? 0 : 26)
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
