import SpriteKit
import UIKit

/// Draws one board and turns touches into moves. It never decides a rule: it asks BoardModel and plays the events.
/// Times and curves are the ones of GAME-DESIGN.md, section 12.
///
/// Draw calls: the still parts are one texture (BoardPainter), all shadows share one texture on one layer, fog and
/// particles share one texture each, so a 10 x 10 board stays well below 40 draw calls.
@MainActor
final class BoardScene: SKScene {

    private enum Layer {
        static let base: CGFloat = 0
        static let tiles: CGFloat = 3           // under the glow, so a finished bed lights up as a whole
        static let glow: CGFloat = 5
        static let plantShadows: CGFloat = 8
        static let plants: CGFloat = 10
        static let pebbles: CGFloat = 20
        static let hose: CGFloat = 30
        static let hint: CGFloat = 40
        static let shadows: CGFloat = 45
        static let hedgehogs: CGFloat = 50      // plus the row, so the front row covers the back row
        static let fog: CGFloat = 70
        static let show: CGFloat = 80
        static let nose: CGFloat = 85
        static let words: CGFloat = 90
    }

    private let model: BoardModel
    private let world: WorldColors
    private let art: BoardArt
    private var geometry = BoardGeometry(side: 0, n: 5)
    private let board = SKNode()
    private let baseSprite = SKSpriteNode()
    private let hintShade = SKSpriteNode()
    private let hintFrames = SKSpriteNode()
    private var plantNodes: [Int: SKSpriteNode] = [:]
    private var pebbleNodes: [Int: SKSpriteNode] = [:]
    private var tileNodes: [Int: SKSpriteNode] = [:]
    private var glowNodes: [Int: SKNode] = [:]
    private var lastHome: Int?
    private var homeNodes: [Int: SKNode] = [:]
    private var shadowNodes: [Int: SKSpriteNode] = [:]
    private var fogNodes: [Int: SKNode] = [:]
    private var particles: ParticlePool?
    private var hasOpened = false

    private var lastTap: (cell: Int, time: TimeInterval)?
    private var drag: (removes: Bool, seen: Set<Int>)?

    private weak var skView: SKView?
    private var clock: TimeInterval = 0
    private var movingUntil: TimeInterval = 0

    /// Under a panel or an ad. What is moving right now lands first, then nothing moves; a sniff stops at once, or the
    /// hedgehog would move in (and be paid) behind the pause panel (R03-03). SpriteView's own `isPaused` did not do it.
    var holdsStill = false {
        didSet {
            guard oldValue != holdsStill else { return }
            restTask?.cancel()
            guard !holdsStill else { return restSoon() }
            isPaused = false
            draw()
            skView?.preferredFramesPerSecond = 60
        }
    }
    /// Until then a board that holds still is drawn all the same.
    private var drawUntil: TimeInterval = 0
    private var restTask: Task<Void, Never>?
    /// Setting "Less motion" or the system's Reduce Motion: no sway, breathing, shake or win hop. Fades stay.
    var isCalm = false
    /// Setting "Stronger bed lines".
    var strongLines = false {
        didSet { if oldValue != strongLines { redrawBase() } }
    }
    /// Font of the combo words.
    var displayFontName = "AvenirNext-Heavy"

    /// - Parameter art: textures made and preloaded before the board opens (SpikyBoardView does this). Without it the
    ///   scene makes its own and loads pictures on first use (fine for the small onboarding board).
    init(model: BoardModel, world: WorldColors, art: BoardArt? = nil) {
        self.model = model
        self.world = world
        self.art = art ?? BoardArt(displayFontName: FontRegistry.postScriptName(file: "grandstander-900") ?? "AvenirNext-Heavy")
        super.init(size: CGSize(width: 360, height: 366))
        scaleMode = .resizeFill
        anchorPoint = CGPoint(x: 0.5, y: 0.5)
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: Building

    override func didMove(to view: SKView) {
        skView = view
        view.isMultipleTouchEnabled = false
        view.ignoresSiblingOrder = true
        if board.parent == nil {
            addChild(board)
        }
        model.onEvents = { [weak self] events in self?.show(events) }
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appIsBack), name: UIApplication.didBecomeActiveNotification, object: nil)
        rebuild()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if board.parent != nil, abs(min(size.width, size.height - 6) - geometry.side) > 0.5 { rebuild() }
    }

    /// The board opens with the plants popping up in a diagonal wave the first time it gets a real size.
    private func rebuild() {
        guard size.width > 50, size.height > 56 else { return }
        let animated = !hasOpened && !isCalm
        hasOpened = true
        draw()
        geometry = BoardGeometry(side: min(size.width, size.height - 6), n: model.level.n)
        board.removeAllChildren()
        plantNodes.removeAll()
        pebbleNodes.removeAll()
        tileNodes.removeAll()
        glowNodes.removeAll()
        homeNodes.removeAll()
        shadowNodes.removeAll()
        fogNodes.removeAll()
        baseSprite.zPosition = Layer.base
        board.addChild(baseSprite)
        for layer in [hintShade, hintFrames] {
            layer.removeAllActions()
            layer.isHidden = true
            layer.zPosition = Layer.hint
            board.addChild(layer)
        }
        hintFrames.zPosition = Layer.hint + 1
        particles = ParticlePool(parent: board, zPosition: Layer.show)
        redrawBase()

        let n = model.level.n
        for cell in 0..<model.level.cellCount where model.level.beds[cell] >= 0 {
            let plant = makePlant(cell)
            if animated {
                plant.setScale(0)
                let wait = 0.12 + Double(cell / n + cell % n) * 0.026
                plant.run(.sequence([.wait(forDuration: wait), Self.pop(to: 1, duration: 0.32)]))
            }
            switch model.state.cells[cell] {
            case .hedgehog:
                plant.isHidden = true
                addHome(cell, isNew: false)
            case .pebble:
                setPebble(cell, isAuto: false, delay: nil)
            case .empty:
                if model.autoPebbles && model.blocked[cell] { setPebble(cell, isAuto: true, delay: nil) }
            case .pond:
                break
            }
            if model.fogged[cell] { addFog(cell) }
        }
        if let picture = BoardPainter.hose(level: model.level, geometry: geometry) {
            let hose = SKSpriteNode(texture: picture, size: CGSize(width: geometry.side, height: geometry.side))
            hose.zPosition = Layer.hose
            board.addChild(hose)
        }
        for bed in model.tables.beds.indices where isFinished(bed) { addGlow(bed, isNew: false) }
        if let hint = model.openHint { showHint(hint) }
        if animated { moving(for: 0.12 + Double(2 * n) * 0.026 + 0.32) }
    }

    private func redrawBase() {
        guard geometry.side > 50 else { return }
        let texture = BoardPainter.base(
            level: model.level,
            plants: model.plants,
            fogged: model.fogged,
            world: world,
            geometry: geometry,
            strongLines: strongLines
        )
        baseSprite.texture = texture
        baseSprite.size = CGSize(width: geometry.side, height: geometry.side + 6)
        // The picture is 6 pt taller than the board, for the lip of the rim.
        baseSprite.position = CGPoint(x: 0, y: -3)
    }

    private func texture(_ name: String) -> SKTexture {
        return art.texture(name)
    }

    /// Plants stand on the lower part of their cell. Anchor (0.5, 0.9 from the top) from sprites.json.
    private func makePlant(_ cell: Int) -> SKSpriteNode {
        let plant = model.plants[model.level.beds[cell]]
        let side = geometry.cell * 0.9
        let node = SKSpriteNode(texture: texture(plant.assetName), size: CGSize(width: side, height: side))
        node.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        let center = geometry.center(cell)
        node.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.36)
        node.zPosition = Layer.plants
        node.isHidden = model.fogged[cell]
        board.addChild(node)
        plantNodes[cell] = node
        // A soft shadow on the soil. A child, so it pops up, bends and leaves together with the plant.
        let shadow = SKSpriteNode(texture: art.shadow, size: CGSize(width: geometry.cell * 0.78, height: geometry.cell * 0.24))
        shadow.position = CGPoint(x: 0, y: geometry.cell * 0.035)
        shadow.zPosition = Layer.plantShadows - Layer.plants
        shadow.alpha = 0.75
        node.addChild(shadow)
        startSway(node, cell: cell)
        return node
    }

    /// Sway 2 degrees, each plant with its own rhythm.
    private func startSway(_ plant: SKSpriteNode, cell: Int) {
        guard !isCalm else { return }
        let time = 2.0 + Double(cell % 5) * 0.12
        let sway = SKAction.sequence([
            Self.ease(.rotate(toAngle: 0.035, duration: time)),
            Self.ease(.rotate(toAngle: -0.035, duration: time))
        ])
        plant.run(.repeatForever(sway), withKey: "sway")
    }

    /// Nil delay = no animation.
    private func setPebble(_ cell: Int, isAuto: Bool, delay: TimeInterval?) {
        pebbleNodes[cell]?.removeFromParent()
        let side = geometry.cell * (isAuto ? 0.36 : 0.56)
        let node = SKSpriteNode(texture: texture("pebble"), size: CGSize(width: side, height: side))
        node.position = geometry.center(cell)
        node.zPosition = model.fogged[cell] ? Layer.fog + 1 : Layer.pebbles
        node.name = isAuto ? "auto" : "own"
        board.addChild(node)
        pebbleNodes[cell] = node
        let shadow = SKSpriteNode(texture: art.shadow, size: CGSize(width: side * 1.15, height: side * 0.62))
        shadow.position = CGPoint(x: 0, y: -side * 0.2)
        shadow.zPosition = -1
        node.addChild(shadow)
        fogNodes[cell]?.alpha = 0.5

        // The spot itself goes darker: ruled out. Stronger for the player's own pebbles than for auto pebbles.
        tileNodes[cell]?.removeFromParent()
        let tile = SKSpriteNode(texture: art.tile, size: CGSize(width: geometry.cell * 0.86, height: geometry.cell * 0.86))
        tile.color = UIColor(hex: 0x421A16)
        tile.colorBlendFactor = 1
        tile.position = geometry.center(cell)
        tile.zPosition = Layer.tiles
        let depth: CGFloat = isAuto ? 0.13 : 0.2
        tile.alpha = delay == nil ? depth : 0
        board.addChild(tile)
        tileNodes[cell] = tile

        guard let wait = delay else {
            plantNodes[cell]?.alpha = 0
            return
        }
        tile.run(.sequence([.wait(forDuration: wait), .fadeAlpha(to: depth, duration: 0.16)]))
        node.setScale(0)
        node.run(.sequence([.wait(forDuration: wait), Self.pop(to: 1, duration: isAuto ? 0.22 : 0.18)]))
        plantNodes[cell]?.run(.sequence([.wait(forDuration: wait), Self.ease(.fadeOut(withDuration: 0.16))]), withKey: "back")
        moving(for: wait + 0.25)
    }

    private func removePebble(_ cell: Int) {
        pebbleNodes[cell]?.removeFromParent()
        pebbleNodes[cell] = nil
        clearTile(cell)
        fogNodes[cell]?.alpha = 1
        guard let plant = plantNodes[cell], !model.fogged[cell], model.state.cells[cell] != .hedgehog else { return }
        plant.removeAction(forKey: "back")
        plant.alpha = 1
        plant.setScale(0.2)
        plant.run(Self.pop(to: 1, duration: 0.26), withKey: "back")
        moving(for: 0.3)
    }

    private func clearTile(_ cell: Int) {
        guard let tile = tileNodes.removeValue(forKey: cell) else { return }
        tile.run(.sequence([.fadeOut(withDuration: 0.12), .removeFromParent()]))
    }

    /// Small stones on every spot that the hedgehogs rule out, in a wave from the new one.
    private func refreshAutoPebbles(from cell: Int?) {
        let n = model.level.n
        for index in 0..<model.level.cellCount where model.level.beds[index] >= 0 {
            guard model.state.cells[index] == .empty else { continue }
            let wanted = model.autoPebbles && model.blocked[index]
            if wanted && pebbleNodes[index] == nil {
                var ring = 0
                if let start = cell {
                    ring = max(abs(index / n - start / n), abs(index % n - start % n))
                }
                setPebble(index, isAuto: true, delay: isCalm ? nil : 0.26 + Double(ring) * 0.028)
            } else if !wanted && pebbleNodes[index]?.name == "auto" {
                removePebble(index)
            }
        }
    }

    /// Call when the "Auto pebbles" setting changed.
    func autoPebblesChanged() {
        refreshAutoPebbles(from: nil)
    }

    // MARK: Hedgehogs

    /// A home holds the position on the ground; its "body" child is scaled for squash and stretch, with its anchor at
    /// the feet (0.5, 0.885 from the top in sprites.json). The shadow lies on its own layer, one texture for all.
    @discardableResult
    private func addHome(_ cell: Int, isNew: Bool) -> SKNode {
        let unit = geometry.cell
        let center = geometry.center(cell)
        let feet = CGPoint(x: center.x, y: center.y - unit * 0.4)
        let home = SKNode()
        home.position = feet
        home.zPosition = Layer.hedgehogs + CGFloat(cell / model.level.n)

        let shadow = SKSpriteNode(texture: art.shadow, size: CGSize(width: unit * 0.86, height: unit * 0.28))
        shadow.position = CGPoint(x: feet.x, y: feet.y + unit * 0.04)
        shadow.zPosition = Layer.shadows
        board.addChild(shadow)
        shadowNodes[cell] = shadow

        let side = unit * 1.44
        let who = model.neighbor(at: cell)
        let body = SKSpriteNode(texture: texture(who.assetName(.idle)), size: CGSize(width: side, height: side))
        body.anchorPoint = CGPoint(x: 0.5, y: 0.115)
        body.name = "body"
        home.addChild(body)
        board.addChild(home)
        homeNodes[cell] = home

        let isAsleep = model.level.sleepers.contains(cell)
        if isNew {
            dropIn(body, shadow: shadow, cell: cell)
        } else {
            startIdle(body, cell: cell, isAsleep: isAsleep)
            if isAsleep { snore(above: home) }
        }
        return home
    }

    /// Drops from 1.5 cells above, stretch 1.1 in the air, squash 0.78 on landing, 10 leaves, happy face 1.1 s. 420 ms.
    private func dropIn(_ body: SKSpriteNode, shadow: SKSpriteNode, cell: Int) {
        let who = model.neighbor(at: cell)
        let unit = geometry.cell
        body.position.y = isCalm ? 0 : unit * 1.5
        body.xScale = isCalm ? 1 : 0.92
        body.yScale = isCalm ? 1 : 1.1
        if !isCalm {
            shadow.setScale(0.3)
            shadow.alpha = 0.3
            shadow.run(.group([Self.ease(.scale(to: 1, duration: 0.21)), .fadeIn(withDuration: 0.21)]))
        }
        let fall = SKAction.moveTo(y: 0, duration: 0.21)
        fall.timingMode = .easeIn
        let land = SKAction.sequence([
            .run { [weak self] in
                guard let self = self else { return }
                body.texture = self.texture(who.assetName(.happy))
                self.crumbs(at: cell)
                self.leaves(at: cell, count: 10)
                self.bendNeighbors(of: cell)
            },
            .scaleX(to: 1.2, y: 0.78, duration: 0.07),
            .scaleX(to: 0.95, y: 1.07, duration: 0.08),
            .scaleX(to: 1, y: 1, duration: 0.06)
        ])
        body.run(.sequence([isCalm ? .wait(forDuration: 0) : fall, land, .wait(forDuration: 1.1)])) { [weak self, weak body] in
            guard let self = self, let body = body, self.model.state.status == .playing else { return }
            body.texture = self.texture(who.assetName(.idle))
            self.startIdle(body, cell: cell, isAsleep: false)
        }
        moving(for: 0.5)
    }

    /// The plants beside a landing lean away for a moment and swing back.
    private func bendNeighbors(of cell: Int) {
        guard !isCalm else { return }
        let n = model.level.n
        for (offset, angle) in [(-1, CGFloat(0.3)), (1, CGFloat(-0.3))] {
            let column = cell % n + offset
            guard column >= 0, column < n, let plant = plantNodes[cell + offset], plant.alpha > 0.5 else { continue }
            let away = SKAction.rotate(toAngle: angle, duration: 0.09)
            away.timingMode = .easeOut
            plant.removeAction(forKey: "sway")
            plant.run(.sequence([
                away,
                Self.ease(.rotate(toAngle: -angle * 0.35, duration: 0.16)),
                Self.ease(.rotate(toAngle: 0, duration: 0.14)),
                .run { [weak self, weak plant] in
                    guard let self = self, let plant = plant else { return }
                    self.startSway(plant, cell: cell + offset)
                }
            ]), withKey: "bend")
        }
    }

    /// Breathing 2.6 s and a blink every 4.3 s with an offset per hedgehog. Sleepers breathe deeper and never blink.
    private func startIdle(_ body: SKSpriteNode, cell: Int, isAsleep: Bool) {
        guard !isCalm else { return }
        let depth: CGFloat = isAsleep ? 0.035 : 0.018
        let half: TimeInterval = isAsleep ? 2.4 : 1.3
        let breathe = SKAction.sequence([
            Self.ease(.scaleX(to: 1 - depth, y: 1 + depth, duration: half)),
            Self.ease(.scaleX(to: 1 + depth * 0.5, y: 1 - depth * 0.5, duration: half))
        ])
        body.run(.repeatForever(breathe), withKey: "breathe")
        guard !isAsleep else { return }
        let who = model.neighbor(at: cell)
        let open = texture(who.assetName(.idle))
        let shut = texture(who.assetName(.happy))
        let blink = SKAction.sequence([
            .wait(forDuration: 4.17),
            .setTexture(shut),
            .wait(forDuration: 0.13),
            .setTexture(open)
        ])
        let start = SKAction.wait(forDuration: Double((cell * 731) % 4300) / 1000)
        body.run(.sequence([start, .repeatForever(blink)]), withKey: "blink")
    }

    /// Little "z" letters rising over Snooze.
    private func snore(above home: SKNode) {
        guard !isCalm else { return }
        let unit = geometry.cell
        let rise = SKAction.run { [weak self, weak home] in
            guard let self = self, let home = home else { return }
            let letter = SKLabelNode(text: "z")
            letter.fontName = self.displayFontName
            letter.fontSize = unit * 0.3
            letter.fontColor = UIColor(hex: 0x5B3A9E)
            letter.position = CGPoint(x: unit * 0.3, y: unit * 1.05)
            letter.zPosition = 1
            letter.alpha = 0
            letter.setScale(0.6)
            home.addChild(letter)
            let up = SKAction.moveBy(x: unit * 0.22, y: unit * 0.45, duration: 1.6)
            up.timingMode = .easeOut
            letter.run(.sequence([
                .group([up, .scale(to: 1.1, duration: 1.6), .sequence([.fadeIn(withDuration: 0.3), .wait(forDuration: 0.8), .fadeOut(withDuration: 0.5)])]),
                .removeFromParent()
            ]))
        }
        home.run(.repeatForever(.sequence([.wait(forDuration: 1.1), rise])), withKey: "snore")
    }

    private func hop(_ cell: Int, height: CGFloat = 0.26, delay: TimeInterval = 0) {
        guard let body = homeNodes[cell]?.childNode(withName: "body") as? SKSpriteNode else { return }
        let isAsleep = model.level.sleepers.contains(cell) && model.state.status != .won
        if isAsleep {
            // Snooze cannot be moved: a tap only makes it wobble.
            body.run(.sequence([
                .wait(forDuration: delay),
                .rotate(toAngle: 0.12, duration: 0.07),
                .rotate(toAngle: -0.1, duration: 0.12),
                .rotate(toAngle: 0.05, duration: 0.1),
                .rotate(toAngle: 0, duration: 0.08)
            ]), withKey: "hop")
            moving(for: delay + 0.4)
            return
        }
        let lift = geometry.cell * height
        let up = SKAction.moveTo(y: lift, duration: 0.16)
        up.timingMode = .easeOut
        let down = SKAction.moveTo(y: 0, duration: 0.16)
        down.timingMode = .easeIn
        body.run(.sequence([
            .wait(forDuration: delay),
            .scaleX(to: 1.1, y: 0.88, duration: 0.05),
            .group([up, .scaleX(to: 0.96, y: 1.05, duration: 0.16)]),
            down,
            .scaleX(to: 1.08, y: 0.9, duration: 0.05),
            .scaleX(to: 1, y: 1, duration: 0.06)
        ]), withKey: "hop")
        moving(for: delay + 0.5)
    }

    // MARK: Fog

    private func addFog(_ cell: Int) {
        let unit = geometry.cell
        let cloud = SKSpriteNode(texture: art.fog, size: CGSize(width: unit * 1.22, height: unit * 1.22))
        let center = geometry.center(cell)
        cloud.position = CGPoint(x: center.x, y: center.y - unit * 0.06)
        cloud.zPosition = Layer.fog
        board.addChild(cloud)
        fogNodes[cell] = cloud
        if pebbleNodes[cell] != nil { cloud.alpha = 0.5 }
        if !isCalm {
            let drift = SKAction.sequence([
                Self.ease(.moveBy(x: unit * 0.06, y: unit * 0.03, duration: 2.2 + Double(cell % 4) * 0.2)),
                Self.ease(.moveBy(x: -unit * 0.06, y: -unit * 0.03, duration: 2.2 + Double(cell % 3) * 0.2))
            ])
            cloud.run(.repeatForever(drift))
        }
    }

    /// The cloud grows to 1.7 and fades in 520 ms; the bed colour appears underneath.
    private func liftFog(_ cells: [Int]) {
        for cell in cells {
            guard let cloud = fogNodes.removeValue(forKey: cell) else { continue }
            cloud.removeAllActions()
            cloud.run(.sequence([
                .wait(forDuration: 0.26),
                .group([Self.ease(.scale(to: 1.7, duration: 0.52)), .fadeOut(withDuration: 0.52)]),
                .removeFromParent()
            ]))
        }
        moving(for: 0.85)
        run(.wait(forDuration: 0.3)) { [weak self] in
            guard let self = self else { return }
            self.redrawBase()
            // A finished bed that was partly in fog lights up as a whole.
            for bed in Array(self.glowNodes.keys) where self.isFinished(bed) { self.addGlow(bed, isNew: false) }
            for cell in cells {
                self.pebbleNodes[cell]?.zPosition = Layer.pebbles
                if self.model.state.cells[cell] == .pebble, let plant = self.plantNodes[cell] {
                    // Stays out of sight under the pebble, and grows back when the pebble goes.
                    plant.isHidden = false
                    plant.alpha = 0
                    continue
                }
                guard self.model.state.cells[cell] == .empty, let plant = self.plantNodes[cell] else { continue }
                plant.isHidden = false
                if self.pebbleNodes[cell] == nil {
                    plant.alpha = 1
                    plant.setScale(0)
                    plant.run(Self.pop(to: 1, duration: 0.32))
                }
            }
            self.refreshAutoPebbles(from: nil)
        }
    }

    // MARK: Playing events

    private func show(_ events: [SpikyEvent]) {
        for event in events {
            switch event {
            case .mark(let cell):
                setPebble(cell, isAuto: false, delay: 0)
                dust(at: cell, count: 5)
            case .unmark(let cell):
                removePebble(cell)
                refreshAutoPebbles(from: nil)
            case .refuse(let cell):
                wiggle(cell)
            case .place(let cell):
                pebbleNodes[cell]?.removeFromParent()
                pebbleNodes[cell] = nil
                clearTile(cell)
                lastHome = cell
                plantNodes[cell]?.run(.fadeOut(withDuration: 0.12))
                addHome(cell, isNew: true)
                refreshAutoPebbles(from: cell)
            case .fogLifted(let cells):
                liftFog(cells)
            case .bedDone(let bed):
                celebrateBed(bed)
            case .ouch(let cell, _):
                playOuch(cell)
            case .won:
                celebrateWin()
            case .lost:
                worry()
            case .revive:
                cheerUp()
            }
        }
    }

    /// A blocked spot: a friendly shake, no heart lost.
    private func wiggle(_ cell: Int) {
        guard let node = pebbleNodes[cell] ?? plantNodes[cell] else { return }
        let step: CGFloat = 3
        let home = geometry.center(cell)
        let rest: CGPoint
        if node === plantNodes[cell] {
            rest = CGPoint(x: home.x, y: home.y - geometry.cell * 0.36)
        } else {
            rest = home
        }
        node.removeAction(forKey: "wiggle")
        node.position = rest
        node.run(.sequence([
            .moveBy(x: step, y: 0, duration: 0.04),
            .moveBy(x: -2 * step, y: 0, duration: 0.08),
            .moveBy(x: 2 * step, y: 0, duration: 0.08),
            .moveBy(x: -step, y: 0, duration: 0.04)
        ]), withKey: "wiggle")
        moving(for: 0.3)
    }

    /// Land 180, puff up to 1.32 with a shake 540, roll away 630; board shakes 380; touching hedgehogs hop. 1350 ms.
    /// Input stays open.
    private func playOuch(_ cell: Int) {
        let unit = geometry.cell
        let who = model.neighbor(at: cell)
        let side = unit * 1.44
        let center = geometry.center(cell)
        let guest = SKSpriteNode(texture: texture(who.assetName(.idle)), size: CGSize(width: side, height: side))
        guest.anchorPoint = CGPoint(x: 0.5, y: 0.115)
        guest.position = CGPoint(x: center.x, y: center.y + unit * 0.6)
        guest.zPosition = Layer.show
        board.addChild(guest)

        let fall = SKAction.moveTo(y: center.y - unit * 0.4, duration: 0.18)
        fall.timingMode = .easeIn
        let shiver = SKAction.repeat(.sequence([
            .moveBy(x: 2.5, y: 0, duration: 0.03),
            .moveBy(x: -5, y: 0, duration: 0.06),
            .moveBy(x: 2.5, y: 0, duration: 0.03)
        ]), count: 4)
        let direction: CGFloat = cell % model.level.n < model.level.n / 2 ? -1 : 1
        guest.run(.sequence([
            fall,
            .setTexture(texture(who.assetName(.ouch))),
            .run { [weak self] in self?.burst(at: center) },
            .group([Self.pop(to: 1.32, duration: 0.24), shiver]),
            .wait(forDuration: 0.06),
            .run { [weak self] in self?.rollAway(from: center, direction: direction) },
            .removeFromParent()
        ]))
        if !isCalm {
            let shake = SKAction.sequence([
                .wait(forDuration: 0.18),
                .moveBy(x: 5, y: 0, duration: 0.04), .moveBy(x: -9, y: 0, duration: 0.07),
                .moveBy(x: 7, y: 0, duration: 0.07), .moveBy(x: -5, y: 0, duration: 0.07),
                .moveBy(x: 2, y: 0, duration: 0.05)
            ])
            board.run(.sequence([shake, .move(to: .zero, duration: 0)]), withKey: "shake")
        }
        for other in homeNodes.keys where SpikyEngine.touches(n: model.level.n, other, cell) {
            hop(other, delay: 0.12)
        }
        setPebble(cell, isAuto: false, delay: isCalm ? nil : 0.7)
        moving(for: 1.4)
    }

    private func rollAway(from center: CGPoint, direction: CGFloat) {
        let unit = geometry.cell
        let ball = SKSpriteNode(texture: texture("ball"), size: CGSize(width: unit * 0.95, height: unit * 0.95))
        ball.position = CGPoint(x: center.x, y: center.y - unit * 0.1)
        ball.zPosition = Layer.show
        board.addChild(ball)
        let away = SKAction.moveBy(x: direction * geometry.side * 0.95, y: 0, duration: 0.63)
        away.timingMode = .easeIn
        let bounce = SKAction.sequence([
            Self.ease(.moveBy(x: 0, y: unit * 0.3, duration: 0.13)), Self.ease(.moveBy(x: 0, y: -unit * 0.3, duration: 0.13)),
            Self.ease(.moveBy(x: 0, y: unit * 0.15, duration: 0.12)), Self.ease(.moveBy(x: 0, y: -unit * 0.15, duration: 0.12))
        ])
        let spin = SKAction.rotate(byAngle: -direction * 11, duration: 0.63)
        if !isCalm {
            // A little dust behind the ball. On its own node, because the ball itself spins and fades.
            run(.repeat(.sequence([
                .wait(forDuration: 0.09),
                .run { [weak self, weak ball] in
                    guard let self = self, let ball = ball, ball.parent != nil else { return }
                    self.puff(at: ball.position)
                }
            ]), count: 5))
        }
        ball.run(.sequence([
            .group([away, bounce, spin, .sequence([.wait(forDuration: 0.5), .fadeOut(withDuration: 0.13)])]),
            .removeFromParent()
        ]))
    }

    /// Everybody who belongs in this bed has moved in.
    private func isFinished(_ bed: Int) -> Bool {
        let cells = model.tables.beds[bed]
        return !cells.isEmpty && cells.filter { model.state.cells[$0] == .hedgehog }.count >= model.level.k
    }

    /// A finished bed stays a little brighter, so the player sees at a glance what is done.
    private func addGlow(_ bed: Int, isNew: Bool) {
        glowNodes[bed]?.removeFromParent()
        let light = SKSpriteNode(
            texture: BoardPainter.bedGlow(level: model.level, bed: bed, fogged: model.fogged, geometry: geometry),
            size: CGSize(width: geometry.side, height: geometry.side)
        )
        light.zPosition = Layer.glow
        light.alpha = isNew ? 0 : 0.14
        board.addChild(light)
        glowNodes[bed] = light
        if isNew { light.run(.sequence([.wait(forDuration: 0.3), Self.ease(.fadeAlpha(to: 0.14, duration: 0.5))])) }
    }

    /// A wave of light runs through the bed from the new hedgehog outwards (40 ms per ring), its plants bloom and
    /// leaves fly. 620 ms.
    private func celebrateBed(_ bed: Int) {
        addGlow(bed, isNew: true)
        let n = model.level.n
        let start = lastHome ?? model.tables.beds[bed].first ?? 0
        for cell in model.tables.beds[bed] where !model.fogged[cell] {
            let ring = isCalm ? 0 : max(abs(cell / n - start / n), abs(cell % n - start % n))
            let wait = 0.3 + Double(ring) * 0.04
            let light = SKSpriteNode(texture: art.tile, size: CGSize(width: geometry.cell * 0.94, height: geometry.cell * 0.94))
            light.color = UIColor(hex: 0xFFFAD7)
            light.colorBlendFactor = 1
            light.position = geometry.center(cell)
            light.zPosition = Layer.glow + 1
            light.alpha = 0
            board.addChild(light)
            light.run(.sequence([
                .wait(forDuration: wait),
                Self.ease(.fadeAlpha(to: 0.7, duration: 0.14)),
                Self.ease(.fadeOut(withDuration: 0.34)),
                .removeFromParent()
            ]))
            if !isCalm, let plant = plantNodes[cell], plant.alpha > 0.5 {
                plant.run(.sequence([
                    .wait(forDuration: wait),
                    Self.ease(.scale(to: 1.12, duration: 0.14)),
                    Self.ease(.scale(to: 1, duration: 0.2))
                ]), withKey: "bloom")
            }
            run(.wait(forDuration: wait + 0.04)) { [weak self] in
                self?.leaves(at: cell, count: 3)
            }
        }
        moving(for: 1.2)
    }

    /// Hedgehogs hop in a wave, petals from both sides.
    private func celebrateWin() {
        for (order, cell) in homeNodes.keys.sorted().enumerated() {
            guard let body = homeNodes[cell]?.childNode(withName: "body") as? SKSpriteNode else { continue }
            let who = model.neighbor(at: cell)
            let wait = 0.52 + Double(order % 9) * 0.07
            run(.wait(forDuration: wait)) { [weak self] in
                guard let self = self else { return }
                body.removeAction(forKey: "blink")
                self.homeNodes[cell]?.removeAction(forKey: "snore")
                body.texture = self.texture(who.assetName(.happy))
                if self.isCalm { return }
                self.hop(cell)
                let again = SKAction.sequence([
                    .wait(forDuration: 0.7),
                    .run { [weak self] in self?.hop(cell, height: 0.24) }
                ])
                self.homeNodes[cell]?.run(.repeat(again, count: 3))
            }
        }
        run(.wait(forDuration: 0.5)) { [weak self] in self?.petals() }
        moving(for: 4.2)
    }

    private func worry() {
        for (cell, home) in homeNodes {
            guard let body = home.childNode(withName: "body") as? SKSpriteNode, !model.level.sleepers.contains(cell) else { continue }
            body.removeAction(forKey: "blink")
            body.texture = texture(model.neighbor(at: cell).assetName(.ouch))
        }
    }

    private func cheerUp() {
        for (cell, home) in homeNodes {
            guard let body = home.childNode(withName: "body") as? SKSpriteNode, !model.level.sleepers.contains(cell) else { continue }
            body.texture = texture(model.neighbor(at: cell).assetName(.idle))
            startIdle(body, cell: cell, isAsleep: false)
            hop(cell, delay: Double(cell % 7) * 0.05)
        }
    }

    /// Gold letters with a dark outline, drawn as one picture: SKLabelNode moves a stroked text off its baseline,
    /// so two labels never line up. The outline goes first, because a stroke covers half of its own letters.
    private static func wordTexture(_ word: String, font: UIFont) -> SKTexture {
        let ink = UIColor(hex: 0x43261A)
        let outline = NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: ink, .strokeColor: ink, .strokeWidth: -18])
        let letters = NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: UIColor(hex: 0xFFE27A)])
        let margin = ceil(font.pointSize * 0.2)
        let box = letters.size()
        let size = CGSize(width: ceil(box.width) + margin * 2, height: ceil(box.height) + margin * 2)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.setLineJoin(.round)
            outline.draw(at: CGPoint(x: margin, y: margin))
            letters.draw(at: CGPoint(x: margin, y: margin))
        }
        return SKTexture(image: image)
    }

    /// Combo words from the second right hedgehog in a row. 900 ms.
    /// Each step is a little bigger; from the third on sparks fly, and the fifth brings petals.
    func showWord(_ word: String, at cell: Int, step: Int = 1) {
        let center = geometry.center(cell)
        let size = max(22, min(30, geometry.side * 0.07)) * (0.92 + CGFloat(step) * 0.06)
        let picture = SKSpriteNode(texture: Self.wordTexture(word, font: UIFont(name: displayFontName, size: size) ?? UIFont.systemFont(ofSize: size, weight: .black)))
        // The whole word stays on the board, also at its biggest moment (1.1) and a little turned (R01 B-053).
        let full = picture.size.width * 1.1
        let fit = min(1, (geometry.side - 8) / full)
        picture.setScale(fit)
        let limit = max(0, (geometry.side - full * fit) / 2 - 4)
        let node = SKNode()
        node.position = CGPoint(x: min(limit, max(-limit, center.x)), y: min(geometry.side / 2 - 40, center.y + geometry.cell * 0.5))
        node.zPosition = Layer.words
        node.addChild(picture)
        board.addChild(node)
        node.setScale(0)
        node.zRotation = isCalm ? 0 : -0.06
        node.run(.sequence([
            Self.pop(to: 1, duration: 0.18),
            .group([Self.ease(.moveBy(x: 0, y: 26, duration: 0.72)), .sequence([.wait(forDuration: 0.45), .fadeOut(withDuration: 0.27)])]),
            .removeFromParent()
        ]))
        if step >= 3 { sparks(at: node.position, count: 8 + step) }
        if step >= 5, model.state.status == .playing { petals(count: 14) }
        moving(for: 0.95)
    }

    // MARK: Hint

    /// Dims the board and leaves the reason and the result bright. Fades in over 200 ms.
    func showHint(_ hint: SpikySolver.Step) {
        guard geometry.side > 50 else { return }
        let level = model.level
        var lit = Set(hint.cells)
        for unit in hint.from + hint.to {
            switch unit.kind {
            case .row: lit.formUnion(model.tables.rows[unit.id])
            case .col: lit.formUnion(model.tables.cols[unit.id])
            case .hose: lit.formUnion(level.hose)
            case .bed: lit.formUnion(model.tables.beds[unit.id].filter { !model.fogged[$0] })
            }
        }
        lit.formUnion(hint.out)
        lit.formUnion(hint.place)

        let isGood = !hint.place.isEmpty || hint.kind == .fix
        let targets = hint.kind == .fix ? hint.cells : (hint.place.isEmpty ? hint.out : hint.place)
        let size = CGSize(width: geometry.side, height: geometry.side)
        hintShade.texture = BoardPainter.hintShade(level: level, lit: lit, geometry: geometry)
        hintShade.size = size
        hintFrames.texture = BoardPainter.hintFrames(outlined: hint.cells, targets: targets, isGood: isGood, geometry: geometry)
        hintFrames.size = size
        for layer in [hintShade, hintFrames] {
            layer.removeAllActions()
            layer.isHidden = false
            layer.alpha = 0
            layer.run(.fadeIn(withDuration: 0.2))
        }
        if !isCalm {
            hintFrames.run(.sequence([
                .wait(forDuration: 0.2),
                .repeatForever(.sequence([Self.ease(.fadeAlpha(to: 0.72, duration: 0.6)), Self.ease(.fadeAlpha(to: 1, duration: 0.6))]))
            ]))
        }
        moving(for: 0.3)
    }

    func clearHint() {
        for layer in [hintShade, hintFrames] {
            layer.removeAllActions()
            layer.run(.sequence([.fadeOut(withDuration: 0.15), .hide()]))
        }
    }

    // MARK: Sniff

    /// Bramble's nose runs over the board to the spot (950 ms), then `done` moves the hedgehog in.
    func playSniff(to cell: Int, done: @escaping () -> Void) {
        let target = geometry.center(cell)
        guard !isCalm, geometry.side > 50 else {
            done()
            return
        }
        let half = geometry.side / 2
        let nose = SKSpriteNode(texture: texture("sniff"), size: CGSize(width: 64, height: 64))
        nose.position = CGPoint(x: half - 40, y: -half + 30)
        nose.zPosition = Layer.nose
        nose.setScale(0.6)
        board.addChild(nose)
        let first = CGPoint(x: max(-half + 40, target.x - 70), y: target.y - 50)
        let second = CGPoint(x: min(half - 40, target.x + 40), y: target.y - 20)
        let one = SKAction.group([Self.ease(.move(to: first, duration: 0.43)), .scale(to: 1.1, duration: 0.43), .rotate(toAngle: -0.14, duration: 0.43)])
        let two = SKAction.group([Self.ease(.move(to: second, duration: 0.24)), .rotate(toAngle: 0.14, duration: 0.24)])
        let three = SKAction.group([Self.ease(.move(to: target, duration: 0.28)), .scale(to: 0.9, duration: 0.28), .rotate(toAngle: 0, duration: 0.28)])
        let sniffing = SKAction.repeatForever(.sequence([
            .run { [weak self, weak nose] in
                guard let self = self, let nose = nose else { return }
                self.puff(at: nose.position)
            },
            .wait(forDuration: 0.12)
        ]))
        nose.run(sniffing, withKey: "trail")
        nose.run(.sequence([one, two, three])) { [weak nose] in
            nose?.removeAction(forKey: "trail")
            nose?.run(.sequence([.group([.fadeOut(withDuration: 0.18), .scale(to: 0.5, duration: 0.18)]), .removeFromParent()]))
            done()
        }
        moving(for: 1.2)
    }

    // MARK: Particles

    private func dust(at cell: Int, count: Int) {
        guard let pool = particles else { return }
        let center = geometry.center(cell)
        for _ in 0..<count {
            guard let dot = pool.take(art.dot, size: CGSize(width: 7, height: 7), color: UIColor(hex: 0xE9D7BC)) else { return }
            dot.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.2)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let reach = CGFloat.random(in: 8...26)
            let fly = SKAction.moveBy(x: cos(angle) * reach, y: sin(angle) * reach + 6, duration: 0.45)
            fly.timingMode = .easeOut
            pool.fly(dot, .group([fly, .scale(to: 0.1, duration: 0.45)]))
        }
    }

    /// "Ouch!": nine white lines jump out around the hedgehog and three quills fly off.
    private func burst(at center: CGPoint) {
        guard let pool = particles else { return }
        let unit = geometry.cell
        for index in 0..<9 {
            guard let line = pool.take(art.dot, size: CGSize(width: unit * 0.2, height: max(3, unit * 0.07)), color: .white) else { return }
            let angle = CGFloat(index) / 9 * 2 * .pi + 0.3
            line.position = CGPoint(x: center.x + cos(angle) * unit * 0.66, y: center.y + sin(angle) * unit * 0.66)
            line.zRotation = angle
            let out = SKAction.moveBy(x: cos(angle) * unit * 0.32, y: sin(angle) * unit * 0.32, duration: 0.4)
            out.timingMode = .easeOut
            pool.fly(line, .group([out, .fadeOut(withDuration: 0.4), .scaleX(to: 0.2, duration: 0.4)]))
        }
        guard !isCalm else { return }
        for index in 0..<3 {
            guard let quill = pool.take(art.leaf, size: CGSize(width: unit * 0.26, height: unit * 0.09), color: UIColor(hex: 0x7A4A2C)) else { return }
            let angle = CGFloat.pi * (0.25 + 0.25 * CGFloat(index)) + CGFloat.random(in: -0.15...0.15)
            quill.position = CGPoint(x: center.x, y: center.y + unit * 0.2)
            quill.zRotation = angle
            let up = SKAction.moveBy(x: cos(angle) * unit * 0.9, y: sin(angle) * unit * 0.9, duration: 0.28)
            up.timingMode = .easeOut
            let down = SKAction.moveBy(x: cos(angle) * unit * 0.4, y: -unit * 1.1, duration: 0.36)
            down.timingMode = .easeIn
            pool.fly(quill, .group([
                .sequence([up, down]),
                .rotate(byAngle: CGFloat.random(in: -6...6), duration: 0.64),
                .sequence([.wait(forDuration: 0.42), .fadeOut(withDuration: 0.22)])
            ]))
        }
    }

    /// Soil jumps out low to both sides in the moment of landing.
    private func crumbs(at cell: Int) {
        guard !isCalm, let pool = particles else { return }
        let center = geometry.center(cell)
        let unit = geometry.cell
        for index in 0..<6 {
            let size = CGFloat.random(in: 3...6)
            guard let crumb = pool.take(art.dot, size: CGSize(width: size, height: size), color: UIColor(hex: 0x6B4226)) else { return }
            let direction: CGFloat = index % 2 == 0 ? 1 : -1
            crumb.position = CGPoint(x: center.x + direction * unit * 0.22, y: center.y - unit * 0.36)
            let reach = CGFloat.random(in: 0.25...0.6) * unit * direction
            let up = SKAction.moveBy(x: reach * 0.5, y: CGFloat.random(in: 0.12...0.3) * unit, duration: 0.12)
            up.timingMode = .easeOut
            let down = SKAction.moveBy(x: reach * 0.5, y: -unit * 0.3, duration: 0.2)
            down.timingMode = .easeIn
            pool.fly(crumb, .sequence([up, down, .fadeOut(withDuration: 0.12)]))
        }
    }

    /// Gold sparks around a long combo.
    private func sparks(at point: CGPoint, count: Int) {
        guard !isCalm, let pool = particles else { return }
        for index in 0..<count {
            let size = CGFloat.random(in: 5...9)
            guard let spark = pool.take(art.dot, size: CGSize(width: size, height: size), color: UIColor(hex: index % 2 == 0 ? 0xFFE27A : 0xFFFFFF)) else { return }
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            spark.position = point
            let out = SKAction.moveBy(x: cos(angle) * 62, y: sin(angle) * 34, duration: 0.5)
            out.timingMode = .easeOut
            pool.fly(spark, .group([out, .sequence([.wait(forDuration: 0.2), .fadeOut(withDuration: 0.3)]), .scale(to: 0.3, duration: 0.5)]))
        }
    }

    private func puff(at point: CGPoint) {
        guard let pool = particles, let dot = pool.take(art.dot, size: CGSize(width: 9, height: 9), color: .white) else { return }
        dot.position = CGPoint(x: point.x + CGFloat.random(in: -8...8), y: point.y - 18)
        dot.alpha = 0.8
        pool.fly(dot, .group([.moveBy(x: 0, y: -12, duration: 0.4), .fadeOut(withDuration: 0.4), .scale(to: 1.8, duration: 0.4)]))
    }

    private func leaves(at cell: Int, count: Int) {
        let bed = model.level.beds[cell]
        guard bed >= 0, let pool = particles else { return }
        let center = geometry.center(cell)
        for index in 0..<count {
            let size = CGFloat.random(in: 8...16)
            let color = index % 3 == 0 ? UIColor(hex: 0x6CC34C) : UIColor(hex: model.plants[bed].hex)
            guard let leaf = pool.take(art.leaf, size: CGSize(width: size, height: size * 0.6), color: color) else { return }
            leaf.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.2)
            let time = TimeInterval.random(in: 0.7...1.2)
            let sideways = CGFloat.random(in: -70...70)
            let up = SKAction.moveBy(x: sideways * 0.6, y: CGFloat.random(in: 20...60), duration: time * 0.4)
            up.timingMode = .easeOut
            let down = SKAction.moveBy(x: sideways * 0.4, y: -CGFloat.random(in: 40...80), duration: time * 0.6)
            down.timingMode = .easeIn
            pool.fly(leaf, .group([
                .sequence([up, down]),
                .rotate(byAngle: CGFloat.random(in: -5...5), duration: time),
                .sequence([.wait(forDuration: time * 0.6), .fadeOut(withDuration: time * 0.4)])
            ]))
        }
    }

    /// Petals blow in from both sides when everyone is home.
    private func petals(count: Int = 40) {
        guard let pool = particles else { return }
        let half = geometry.side / 2
        let colors = [UIColor(hex: 0xFFACD3), UIColor(hex: 0xFFDF66), UIColor.white, UIColor(hex: 0xC7ABFF), UIColor(hex: 0xB7E97C)]
        for index in 0..<(isCalm ? 12 : count) {
            let fromLeft = index % 2 == 0
            let size = CGFloat.random(in: 10...18)
            guard let petal = pool.take(art.leaf, size: CGSize(width: size, height: size * 0.62), color: colors[index % colors.count]) else { return }
            petal.position = CGPoint(x: fromLeft ? -half - 10 : half + 10, y: CGFloat.random(in: -half * 0.2...half * 0.9))
            petal.alpha = 0
            let time = TimeInterval.random(in: 1.4...2.2)
            let reach = CGFloat.random(in: half * 0.6...half * 1.6)
            let drift = SKAction.moveBy(x: fromLeft ? reach : -reach, y: -CGFloat.random(in: 60...half), duration: time)
            drift.timingMode = .easeOut
            pool.fly(petal, .sequence([
                .wait(forDuration: Double(index / 2) * 0.04),
                .group([
                    drift,
                    .rotate(byAngle: CGFloat.random(in: -7...7), duration: time),
                    .sequence([.fadeIn(withDuration: 0.15), .wait(forDuration: time * 0.6), .fadeOut(withDuration: time * 0.4 - 0.15)])
                ])
            ]))
        }
    }

    // MARK: Frame rate

    /// 120 frames per second on ProMotion phones only while something moves, 60 otherwise.
    private func moving(for seconds: TimeInterval) {
        movingUntil = max(movingUntil, clock + seconds)
    }

    /// Drawing goes on, at least for half a second.
    private func draw() {
        drawUntil = CACurrentMediaTime() + 0.5
        skView?.isPaused = false
    }

    /// No drawing at all behind a panel or an ad. Every picture waits for the graphics chip, on the main thread: when
    /// the chip was busy with the first ad, 50 pictures nobody could see held up the win panel for four minutes (B-021).
    /// By its own clock, because `update` is not called while there are no pictures.
    private func restSoon() {
        restTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self = self, !Task.isCancelled else { return }
                self.restIfSettled()
            }
        }
    }

    private func restIfSettled() {
        let now = CACurrentMediaTime()
        guard holdsStill, let view = skView, !view.isPaused, now > drawUntil, model.isSniffing || now >= movingUntil,
              UIApplication.shared.applicationState == .active else { return }
        isPaused = true
        view.isPaused = true
    }

    /// iOS may have thrown the picture away in the meantime, and it changes `SKView.isPaused` on its own.
    @objc private func appIsBack() {
        draw()
    }

    override func update(_ currentTime: TimeInterval) {
        clock = currentTime
        guard let view = skView else { return }
        if holdsStill, model.isSniffing || currentTime >= movingUntil {
            if view.preferredFramesPerSecond != 10 { view.preferredFramesPerSecond = 10 }
            if !isPaused { isPaused = true }
            return
        }
        let fastest = view.window?.screen.maximumFramesPerSecond ?? 60
        let wanted = currentTime < movingUntil ? min(120, fastest) : 60
        if view.preferredFramesPerSecond != wanted { view.preferredFramesPerSecond = wanted }
    }

    // MARK: Easing

    /// cubic-bezier(.34, 1.56, .64, 1): grows past the target by about 10% and settles.
    private static func pop(to scale: CGFloat, duration: TimeInterval) -> SKAction {
        let over = SKAction.scale(to: scale * 1.1, duration: duration * 0.6)
        over.timingMode = .easeOut
        let settle = SKAction.scale(to: scale, duration: duration * 0.4)
        settle.timingMode = .easeInEaseOut
        return .sequence([over, settle])
    }

    private static func ease(_ action: SKAction) -> SKAction {
        action.timingMode = .easeInEaseOut
        return action
    }

    // MARK: Touches

    /// A second tap counts for the cell of the first tap when it lands in it or just over its edge (12 % of a cell,
    /// about 4 pt on a 10 x 10 board). Further out it is a tap on the next spot (R01 B-010).
    private func cell(for touch: UITouch) -> (cell: Int, isSecond: Bool)? {
        let point = touch.location(in: board)
        if let last = lastTap, touch.timestamp - last.time < 0.28 {
            let center = geometry.center(last.cell)
            let reach = geometry.cell * 0.62
            if abs(point.x - center.x) < reach, abs(point.y - center.y) < reach {
                return (last.cell, true)
            }
        }
        guard let cell = geometry.index(at: point) else { return nil }
        return (cell, false)
    }

    /// Acts on touch down. The second tap within 280 ms on the same cell moves a hedgehog in.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let hit = cell(for: touch) else { return }
        // In Hedgehog mode every quick tap that follows is still the same tap.
        lastTap = hit.isSecond && model.mode == .pebble ? nil : (cell: hit.cell, time: touch.timestamp)
        if model.isOpen, model.state.cells[hit.cell] == .hedgehog { hop(hit.cell) }
        let result = model.touchDown(hit.cell, isSecondTap: hit.isSecond)
        drag = result.canDrag ? (removes: result.removes, seen: Set([hit.cell])) : nil
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var current = drag, let touch = touches.first else { return }
        // Fast fingers skip cells, so all points since the last frame are used.
        for point in event?.coalescedTouches(for: touch) ?? [touch] {
            guard let cell = geometry.index(at: point.location(in: board)), current.seen.insert(cell).inserted else { continue }
            lastTap = nil
            model.dragOver(cell, removes: current.removes)
        }
        drag = current
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        drag = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        drag = nil
    }
}
