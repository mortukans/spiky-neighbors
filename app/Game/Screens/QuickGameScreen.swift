import SwiftUI

/// 21 Quick Game. Size 5 to 10, Easy, Medium, Hard, Two per row (9 and 10 only), best run, Start.
/// The first garden is made in the background while the player looks at the options, so Start is quick.
struct QuickGameScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    @State private var options = QuickOptions()
    @State private var runSeed = QuickRunRules.newRunSeed()
    @State private var isLoaded = false

    var body: some View {
        let palette = MetaPalette(theme: theme)
        MetaScreenFrame(scene: "scene_pumpkin") {
            ScrollView {
                VStack(spacing: 14) {
                    MetaSpeaker(image: "hog_pip_idle", text: app.text("quick.text"))
                    MetaSign(title: app.text("quick.title"))
                    MetaCard {
                        VStack(spacing: 14) {
                            sectionTitle(app.text("quick.size"))
                            sizes
                            sectionTitle(app.text("quick.level"))
                            difficulty
                            MetaSwitchRow(
                                title: app.text("quick.two"),
                                subtitle: app.text("quick.two.sub"),
                                isOn: Binding(
                                    get: { options.twoPerRow && QuickRunRules.allowsTwoPerRow(size: options.size) },
                                    set: { value in apply { $0.twoPerRow = value } }
                                )
                            )
                            .disabled(!QuickRunRules.allowsTwoPerRow(size: options.size))
                            .opacity(QuickRunRules.allowsTwoPerRow(size: options.size) ? 1 : 0.55)
                            Divider().overlay(palette.paperEdge)
                            HStack(spacing: 8) {
                                Image("star_won").resizable().scaledToFit().frame(width: 30, height: 30)
                                    .accessibilityHidden(true)
                                Text("\(app.text("quick.best")): \(bestRun)")
                                    .font(theme.font(.display, size: 20))
                                    .foregroundStyle(palette.ink)
                            }
                            .accessibilityElement(children: .combine)
                            Button(app.text("quick.start"), action: start)
                                .buttonStyle(MetaButtonStyle(theme: theme, tone: .green, height: 62, fontSize: 28))
                        }
                    }
                }
                .padding(.horizontal, palette.side)
                .padding(.bottom, 24)
            }
        }
        .onAppear(perform: load)
    }

    private var bestRun: Int {
        return app.services.save.data.bestScores[QuickRunRules.bestScoreKey] ?? 0
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(theme.font(.display, size: 21))
            .foregroundStyle(MetaPalette(theme: theme).ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var sizes: some View {
        HStack(spacing: 6) {
            ForEach(QuickRunRules.sizes, id: \.self) { size in
                QuickSizeTile(size: size, isOn: options.size == size) {
                    apply { $0.size = size }
                }
            }
        }
    }

    private var difficulty: some View {
        let palette = MetaPalette(theme: theme)
        return HStack(spacing: 4) {
            ForEach(BoardPlan.Difficulty.allCases, id: \.self) { level in
                let isOn = options.difficulty == level
                Button {
                    apply { $0.difficulty = level }
                } label: {
                    Text(app.text(difficultyKey(level)))
                        .font(theme.font(.display, size: 19))
                        .foregroundStyle(isOn ? palette.ink : palette.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(
                            Capsule().fill(isOn ? palette.color("honey", .accent) : Color.clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(palette.woodDark))
    }

    // MARK: Actions

    private func difficultyKey(_ level: BoardPlan.Difficulty) -> String {
        switch level {
        case .easy: return "quick.easy"
        case .medium: return "quick.medium"
        case .hard: return "quick.hard"
        }
    }

    /// Changes the options, saves them and plays the tap.
    private func apply(_ edit: (inout QuickOptions) -> Void) {
        var copy = options
        edit(&copy)
        copy = copy.normalized
        guard copy != options else { return }
        app.services.haptics.tap()
        options = copy
        app.services.save.setValue(metaProgress(with: copy), key: MetaProgress.key)
    }

    private func metaProgress(with quick: QuickOptions) -> MetaProgress {
        var meta = app.services.save.value(MetaProgress.self, key: MetaProgress.key) ?? MetaProgress()
        meta.quick = quick
        return meta
    }

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        options = (app.services.save.value(MetaProgress.self, key: MetaProgress.key) ?? MetaProgress()).quick.normalized
        // Start digging the first garden of the saved choice now.
        let spec = options.spec
        let seed = runSeed
        Task { await QuickBoardCache.shared.prefetch(spec, seed: seed) }
    }

    private func start() {
        let run = QuickRun(options: options, seed: runSeed)
        app.services.haptics.tap()
        app.services.analytics.log(.custom(name: "quick_start", params: [
            "n": String(run.size),
            "difficulty": String(run.difficulty.rawValue),
            "k": run.twoPerRow ? "2" : "1"
        ]))
        app.go(.play(.quick(run)))
    }
}

/// One size choice: the number and a little grid of that size.
private struct QuickSizeTile: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    let size: Int
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        let palette = MetaPalette(theme: theme)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            VStack(spacing: 4) {
                Text(String(size))
                    .font(theme.font(.display, size: 22))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                QuickGridIcon(n: size)
                    .stroke(palette.ink.opacity(0.55), lineWidth: 0.8)
                    .background(palette.color("greenHi", .success).opacity(0.45))
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 34)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(shape.fill(isOn ? palette.color("honey", .accent) : palette.white.opacity(0.8)))
            .overlay(shape.strokeBorder(isOn ? palette.color("honeyLip", .accentDark) : palette.paperEdge, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(app.text("quick.size")) \(size) x \(size)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// n x n grid lines.
private struct QuickGridIcon: Shape {
    let n: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        let count = max(1, n)
        for index in 1..<count {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(count)
            let y = rect.minY + rect.height * CGFloat(index) / CGFloat(count)
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}
