import SpriteKit
import SwiftUI

/// The small boards of the loop: the 4x4 tutorial garden (`TUT` in ui.js) and the twist demos (`DEMO` in ui.js).
/// They use the real engine, BoardModel and BoardScene, like the play screen.
enum TutorialBoards {
    /// `TUT` of ui.js.
    static let tutorialBeds = [0, 0, 0, 1, 0, 0, 1, 1, 2, 3, 3, 1, 3, 3, 3, 1]
    static let tutorialSolution = [1, 7, 8, 14]

    static var tutorial: SpikyLevel {
        return SpikyLevel(n: 4, k: 1, beds: tutorialBeds, sleepers: [], fog: [], hose: [], solution: tutorialSolution)
    }

    /// `DEMO` of ui.js for a twist card. Nil for twists that show a picture instead (twins, confine).
    static func demo(_ key: String) -> SpikyLevel? {
        var level = tutorial
        switch key {
        case "sleeper":
            level.sleepers = [7]
        case "pond":
            level.beds = [0, 0, -1, 1, 0, 0, 1, 1, 2, -1, 3, 1, 3, 3, 3, -1]
        case "fog":
            level.fog = [2, 3, 6]
        case "hose":
            level.hose = [4, 5, 6, 7]
        default:
            return nil
        }
        return level
    }

    /// A model and its scene, ready for `TutorialBoardView`.
    @MainActor
    static func make(
        _ level: SpikyLevel,
        cast: [Neighbor],
        chapter: Chapter,
        plantSeed: UInt32,
        theme: Theme,
        isCalm: Bool,
        strongLines: Bool,
        autoPebbles: Bool = false
    ) -> RunningGame {
        let model = BoardModel(
            level: level,
            plantSeed: plantSeed,
            cast: cast,
            chapter: chapter,
            isPractice: true,
            hearts: 3,
            autoPebbles: autoPebbles
        )
        let scene = BoardScene(model: model, world: WorldColors(theme: theme, chapter: chapter))
        scene.isCalm = isCalm
        scene.strongLines = strongLines
        if let name = FontRegistry.postScriptName(file: "grandstander-900") { scene.displayFontName = name }
        return RunningGame(model: model, scene: scene)
    }
}

/// Draws a small board at `side` points, with glowing cells on top and one VoiceOver element per cell.
struct TutorialBoardView: View {
    let game: RunningGame
    let side: CGFloat
    /// Cells that glow (honey ring, pulsing).
    var glow: [Int] = []
    /// False for the twist demo: the board only plays itself.
    var isTouchable = true
    var isPaused = false

    var body: some View {
        let height = side + 6
        ZStack(alignment: .topLeading) {
            SpriteView(scene: game.scene, isPaused: isPaused, options: [.allowsTransparency])
                .frame(width: side, height: height)
                .allowsHitTesting(isTouchable)
                .accessibilityHidden(true)
            ForEach(glow, id: \.self) { cell in
                GlowRing(cell: cell, geometry: BoardGeometry(side: side, n: game.model.level.n), height: height)
            }
            if isTouchable {
                TutorialAccessibleBoard(model: game.model, side: side, height: height)
            }
        }
        .frame(width: side, height: height)
    }
}

/// The pulsing honey ring on a cell the player should touch.
private struct GlowRing: View {
    let cell: Int
    let geometry: BoardGeometry
    let height: CGFloat

    @Environment(\.theme) private var theme
    @Environment(\.spikyCalm) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let center = geometry.center(cell)
        let size = geometry.cell
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(theme.paint("honeyHi").opacity(pulse ? 0.38 : 0.18))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .stroke(theme.paint("honey"), lineWidth: 4)
            )
            .frame(width: size - 6, height: size - 6)
            .scaleEffect(pulse ? 1.04 : 0.94)
            .position(x: geometry.side / 2 + center.x, y: height / 2 - center.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { pulse = true; return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
            }
    }
}

/// One VoiceOver element per cell: "Row 3, column 4, Tulip bed, empty". Double tap toggles a pebble,
/// the action "Move in" places a hedgehog. Cells the step does not allow are read but do nothing.
private struct TutorialAccessibleBoard: View {
    @ObservedObject var model: BoardModel
    let side: CGFloat
    let height: CGFloat

    var body: some View {
        let geometry = BoardGeometry(side: side, n: model.level.n)
        ZStack {
            ForEach(0..<model.level.cellCount, id: \.self) { cell in
                let center = geometry.center(cell)
                Color.clear
                    .frame(width: geometry.cell, height: geometry.cell)
                    .position(x: side / 2 + center.x, y: height / 2 - center.y)
                    .accessibilityElement()
                    .accessibilityLabel(label(cell))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { if allows(cell) { model.play(.toggle(cell)) } }
                    .accessibilityAction(named: Text(GameText.shared("hint.apply.place"))) {
                        if allows(cell) { model.play(.place(cell)) }
                    }
            }
        }
        .frame(width: side, height: height)
        .allowsHitTesting(false)
    }

    private func allows(_ cell: Int) -> Bool {
        return model.isOpen && (model.allowedCells?.contains(cell) ?? true)
    }

    private func label(_ cell: Int) -> String {
        let text = GameText.shared
        let bed = model.level.beds[cell]
        let bedName: String
        if bed < 0 {
            bedName = text("play.a11y.pond")
        } else if model.fogged[cell] {
            bedName = text("play.a11y.fog")
        } else {
            bedName = text("play.a11y.bed", ["bed": text(model.plants[bed].nameKey)])
        }
        let content: String
        switch model.state.cells[cell] {
        case .hedgehog: content = text("play.a11y.hog")
        case .pebble: content = text("play.a11y.pebble")
        case .pond: content = text("why.pond")
        case .empty: content = text(model.autoPebbles && model.blocked[cell] ? "play.a11y.taken" : "play.a11y.empty")
        }
        return text("play.a11y.cell", [
            "r": String(cell / model.level.n + 1),
            "c": String(cell % model.level.n + 1),
            "bed": bedName,
            "what": content
        ])
    }
}
