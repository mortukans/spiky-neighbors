import SpriteKit
import UIKit

/// Draws one board and turns touches into moves. It never decides a rule: it asks BoardModel and plays the events.
/// Times and curves are the ones of GAME-DESIGN.md, section 12.
@MainActor
final class BoardScene: SKScene {

    private enum Layer {
        static let base: CGFloat = 0
        static let glow: CGFloat = 5
        static let plants: CGFloat = 10
        static let pebbles: CGFloat = 20
        static let hose: CGFloat = 30
        static let hint: CGFloat = 40
        static let hedgehogs: CGFloat = 50      // plus the row, so the front row covers the back row
        static let fog: CGFloat = 70
        static let show: CGFloat = 80
        static let words: CGFloat = 90
    }

    private let model: BoardModel
    private let world: WorldColors
    private var geometry = BoardGeometry(side: 0, n: 5)
    private let board = SKNode()
    private let baseSprite = SKSpriteNode()
    private let hintLayer = SKNode()
    private var plantNodes: [Int: SKSpriteNode] = [:]
    private var pebbleNodes: [Int: SKSpriteNode] = [:]
    private var homeNodes: [Int: SKNode] = [:]
    private var fogNodes: [Int: SKNode] = [:]
    private var textures: [String: SKTexture] = [:]
    private lazy var dotTexture = SKTexture(image: Self.dotImage(isLeaf: false))
    private lazy var leafTexture = SKTexture(image: Self.dotImage(isLeaf: true))

    private var lastTap: (cell: Int, time: TimeInterval)?
    private var drag: (removes: Bool, seen: Set<Int>)?

    /// Setting "Less motion" or the system's Reduce Motion.
    var isCalm = false
    var strongLines = false {
        didSet { if oldValue != strongLines { redrawBase() } }
    }
    /// Font names for the combo words. Take them from Theme.
    var displayFontName = "AvenirNext-Heavy"

    init(model: BoardModel, world: WorldColors) {
        self.model = model
        self.world = world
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
        view.isMultipleTouchEnabled = false
        view.ignoresSiblingOrder = true
        if board.parent == nil {
            addChild(board)
            baseSprite.zPosition = Layer.base
            hintLayer.zPosition = Layer.hint
        }
        model.onEvents = { [weak self] events in self?.show(events) }
        rebuild(animated: !isCalm)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if board.parent != nil, abs(size.width - geometry.side) > 0.5 { rebuild(animated: false) }
    }

    private func rebuild(animated: Bool) {
        guard size.width > 50 else { return }
        geometry = BoardGeometry(side: min(size.width, size.height - 6), n: model.level.n)
        board.removeAllChildren()
        plantNodes.removeAll()
        pebbleNodes.removeAll()
        homeNodes.removeAll()
        fogNodes.removeAll()
        board.addChild(baseSprite)
        hintLayer.removeAllChildren()
        board.addChild(hintLayer)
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
        if let known = textures[name] { return known }
        let made = SKTexture(imageNamed: name)
        textures[name] = made
        return made
    }

    private func makePlant(_ cell: Int) -> SKSpriteNode {
        let plant = model.plants[model.level.beds[cell]]
        let side = geometry.cell * 0.92
        let node = SKSpriteNode(texture: texture(plant.assetName), size: CGSize(width: side, height: side))
        node.anchorPoint = CGPoint(x: 0.5, y: 0.15)
        let center = geometry.center(cell)
        node.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.33)
        node.zPosition = Layer.plants
        node.isHidden = model.fogged[cell]
        board.addChild(node)
        plantNodes[cell] = node
        if !isCalm {
            let time = 2.0 + Double(cell % 5) * 0.12
            let sway = SKAction.sequence([
                Self.ease(.rotate(toAngle: 0.035, duration: time)),
                Self.ease(.rotate(toAngle: -0.035, duration: time))
            ])
            node.run(.repeatForever(sway), withKey: "sway")
        }
        return node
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
        fogNodes[cell]?.alpha = 0.5
        guard let wait = delay else {
            plantNodes[cell]?.alpha = 0
            return
        }
        node.setScale(0)
        node.run(.sequence([.wait(forDuration: wait), Self.pop(to: 1, duration: isAuto ? 0.22 : 0.18)]))
        plantNodes[cell]?.run(.sequence([.wait(forDuration: wait), Self.ease(.fadeOut(withDuration: 0.16))]))
    }

    private func removePebble(_ cell: Int) {
        pebbleNodes[cell]?.removeFromParent()
        pebbleNodes[cell] = nil
        fogNodes[cell]?.alpha = 1
        guard let plant = plantNodes[cell], !model.fogged[cell] else { return }
        plant.removeAction(forKey: "back")
        plant.alpha = 1
        plant.setScale(0.2)
        plant.run(Self.pop(to: 1, duration: 0.26), withKey: "back")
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

    func autoPebblesChanged() {
        refreshAutoPebbles(from: nil)
    }

    // MARK: Hedgehogs

    /// A home is a node on the ground with a shadow and the hedgehog. Scale the "body" for squash and stretch.
    @discardableResult
    private func addHome(_ cell: Int, isNew: Bool) -> SKNode {
        let unit = geometry.cell
        let center = geometry.center(cell)
        let home = SKNode()
        home.position = CGPoint(x: center.x, y: center.y - unit * 0.42)
        home.zPosition = Layer.hedgehogs + CGFloat(cell / model.level.n)

        let shadow = SKShapeNode(ellipseOf: CGSize(width: unit * 0.8, height: unit * 0.24))
        shadow.fillColor = UIColor(red: 0.24, green: 0.07, blue: 0.1, alpha: 0.3)
        shadow.lineWidth = 0
        shadow.position = CGPoint(x: 0, y: unit * 0.05)
        home.addChild(shadow)

        let side = unit * 1.44
        let who = model.neighbor(at: cell)
        let body = SKSpriteNode(texture: texture(who.assetName(.idle)), size: CGSize(width: side, height: side))
        body.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        body.name = "body"
        body.zPosition = 0.1
        home.addChild(body)
        board.addChild(home)
        homeNodes[cell] = home

        let isAsleep = model.level.sleepers.contains(cell)
        if isNew {
            dropIn(body, cell: cell)
        } else {
            startIdle(body, cell: cell, isAsleep: isAsleep)
        }
        return home
    }

    /// Anticipation in the air, stretch 1.1 while falling, squash 0.78 on landing. 420 ms.
    private func dropIn(_ body: SKSpriteNode, cell: Int) {
        let who = model.neighbor(at: cell)
        let unit = geometry.cell
        body.position.y = isCalm ? 0 : unit * 1.5
        body.xScale = 0.92
        body.yScale = 1.1
        let fall = SKAction.moveTo(y: 0, duration: 0.21)
        fall.timingMode = .easeIn
        let land = SKAction.sequence([
            .run { [weak self] in
                guard let self = self else { return }
                body.texture = self.texture(who.assetName(.happy))
                self.leaves(at: cell, count: 10)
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
    }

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

    private func hop(_ cell: Int, height: CGFloat = 0.26, delay: TimeInterval = 0) {
        guard let body = homeNodes[cell]?.childNode(withName: "body") as? SKSpriteNode else { return }
        let isAsleep = model.level.sleepers.contains(cell) && model.state.status != .won
        let lift = geometry.cell * (isAsleep ? 0.05 : height)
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
    }

    // MARK: Fog

    private func addFog(_ cell: Int) {
        let unit = geometry.cell
        let cloud = SKSpriteNode(texture: texture("fog"), size: CGSize(width: unit * 1.22, height: unit * 1.22))
        cloud.position = geometry.center(cell)
        cloud.zPosition = Layer.fog
        let mark = SKLabelNode(text: "?")
        mark.fontName = displayFontName
        mark.fontSize = unit * 0.34
        mark.fontColor = UIColor(hex: 0x6A78A8)
        mark.verticalAlignmentMode = .center
        mark.zPosition = 0.1
        cloud.addChild(mark)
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
        run(.wait(forDuration: 0.3)) { [weak self] in
            guard let self = self else { return }
            self.redrawBase()
            for cell in cells {
                self.pebbleNodes[cell]?.zPosition = Layer.pebbles
                guard self.model.state.cells[cell] == .empty, let plant = self.plantNodes[cell] else { continue }
                plant.isHidden = false
                if self.pebbleNodes[cell] == nil {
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
            case .lost, .revive:
                break
            }
        }
    }

    private func wiggle(_ cell: Int) {
        guard let node = pebbleNodes[cell] ?? plantNodes[cell] else { return }
        let step: CGFloat = 3
        node.run(.sequence([
            .moveBy(x: step, y: 0, duration: 0.04),
            .moveBy(x: -2 * step, y: 0, duration: 0.08),
            .moveBy(x: 2 * step, y: 0, duration: 0.08),
            .moveBy(x: -step, y: 0, duration: 0.04)
        ]), withKey: "wiggle")
    }

    /// Land, puff up to 1.32 with a shake, curl into a ball and roll off. 1350 ms. Input stays open.
    private func playOuch(_ cell: Int) {
        let unit = geometry.cell
        let who = model.neighbor(at: cell)
        let side = unit * 1.44
        let center = geometry.center(cell)
        let guest = SKSpriteNode(texture: texture(who.assetName(.idle)), size: CGSize(width: side, height: side))
        guest.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        guest.position = CGPoint(x: center.x, y: center.y + unit * 0.58)
        guest.zPosition = Layer.show
        board.addChild(guest)

        let fall = SKAction.moveTo(y: center.y - unit * 0.42, duration: 0.18)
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
            board.run(shake)
        }
        for other in homeNodes.keys where SpikyEngine.touches(n: model.level.n, other, cell) {
            hop(other, delay: 0.12)
        }
        setPebble(cell, isAuto: false, delay: isCalm ? nil : 0.7)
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
        ball.run(.sequence([
            .group([away, bounce, spin, .sequence([.wait(forDuration: 0.5), .fadeOut(withDuration: 0.13)])]),
            .removeFromParent()
        ]))
    }

    private func celebrateBed(_ bed: Int) {
        for cell in model.tables.beds[bed] where !model.fogged[cell] {
            let unit = geometry.cell
            let light = SKShapeNode(rectOf: CGSize(width: unit - 4, height: unit - 4), cornerRadius: unit * 0.22)
            light.fillColor = UIColor(red: 1, green: 0.98, blue: 0.84, alpha: 1)
            light.lineWidth = 0
            light.alpha = 0
            light.position = geometry.center(cell)
            light.zPosition = Layer.glow
            board.addChild(light)
            light.run(.sequence([
                .wait(forDuration: 0.3),
                Self.ease(.fadeAlpha(to: 0.74, duration: 0.25)),
                Self.ease(.fadeAlpha(to: 0.14, duration: 0.37))
            ]))
            run(.wait(forDuration: 0.32 + Double(cell % 5) * 0.04)) { [weak self] in
                self?.leaves(at: cell, count: 3)
            }
        }
    }

    private func celebrateWin() {
        for (order, cell) in homeNodes.keys.sorted().enumerated() {
            guard let body = homeNodes[cell]?.childNode(withName: "body") as? SKSpriteNode else { continue }
            let who = model.neighbor(at: cell)
            let wait = 0.52 + Double(order % 9) * 0.07
            run(.wait(forDuration: wait)) { [weak self] in
                guard let self = self else { return }
                body.removeAction(forKey: "blink")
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
    }

    /// Combo words from the second right hedgehog in a row.
    func showWord(_ word: String, at cell: Int) {
        let center = geometry.center(cell)
        let limit = geometry.side / 2 - 70
        let node = SKNode()
        node.position = CGPoint(x: min(limit, max(-limit, center.x)), y: min(geometry.side / 2 - 40, center.y + geometry.cell * 0.5))
        node.zPosition = Layer.words
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: displayFontName, size: 25) ?? UIFont.systemFont(ofSize: 25, weight: .black),
            .foregroundColor: UIColor(hex: 0xFFE27A),
            .strokeColor: UIColor(hex: 0x43261A),
            .strokeWidth: -14
        ]
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: word, attributes: attributes)
        label.verticalAlignmentMode = .center
        node.addChild(label)
        board.addChild(node)
        node.setScale(0)
        node.run(.sequence([
            Self.pop(to: 1, duration: 0.18),
            .group([Self.ease(.moveBy(x: 0, y: 26, duration: 0.72)), .sequence([.wait(forDuration: 0.45), .fadeOut(withDuration: 0.27)])]),
            .removeFromParent()
        ]))
    }

    // MARK: Hint and tutorial light

    /// Dims the board and leaves the reason and the result bright.
    func showHint(_ hint: SpikySolver.Step) {
        clearHint()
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

        let unit = geometry.cell
        for cell in 0..<level.cellCount where !lit.contains(cell) {
            let shade = SKSpriteNode(color: UIColor(red: 0.15, green: 0.05, blue: 0.16, alpha: 0.5), size: CGSize(width: unit, height: unit))
            shade.position = geometry.center(cell)
            hintLayer.addChild(shade)
        }

        let isGood = !hint.place.isEmpty || hint.kind == .fix
        let targets = hint.kind == .fix ? hint.cells : (hint.place.isEmpty ? hint.out : hint.place)
        for cell in hint.cells where !targets.contains(cell) {
            let ring = SKShapeNode(path: cellPath(cell, inset: 2.5))
            ring.strokeColor = .white
            ring.lineWidth = 3
            hintLayer.addChild(ring)
        }
        for cell in targets {
            let color = isGood ? UIColor(hex: 0x2FA63A) : UIColor(hex: 0xE2384F)
            let ring = SKShapeNode(path: cellPath(cell, inset: 3))
            ring.strokeColor = color
            ring.fillColor = color.withAlphaComponent(0.3)
            ring.lineWidth = 4
            hintLayer.addChild(ring)
            if !isGood {
                // The cross means the same as the red, for players who do not see red.
                let arm = unit * 0.17
                let center = geometry.center(cell)
                let path = CGMutablePath()
                path.move(to: CGPoint(x: center.x - arm, y: center.y - arm))
                path.addLine(to: CGPoint(x: center.x + arm, y: center.y + arm))
                path.move(to: CGPoint(x: center.x + arm, y: center.y - arm))
                path.addLine(to: CGPoint(x: center.x - arm, y: center.y + arm))
                let cross = SKShapeNode(path: path)
                cross.strokeColor = .white
                cross.lineWidth = max(3, unit * 0.09)
                cross.lineCap = .round
                hintLayer.addChild(cross)
            }
        }
        hintLayer.alpha = 0
        hintLayer.run(.fadeIn(withDuration: 0.2))
    }

    func clearHint() {
        hintLayer.removeAllActions()
        hintLayer.removeAllChildren()
    }

    private func cellPath(_ cell: Int, inset: CGFloat) -> CGPath {
        let unit = geometry.cell
        let center = geometry.center(cell)
        let rect = CGRect(x: center.x - unit / 2, y: center.y - unit / 2, width: unit, height: unit).insetBy(dx: inset, dy: inset)
        return CGPath(roundedRect: rect, cornerWidth: unit * 0.22, cornerHeight: unit * 0.22, transform: nil)
    }

    // MARK: Particles

    private func dust(at cell: Int, count: Int) {
        let center = geometry.center(cell)
        for _ in 0..<count {
            let dot = SKSpriteNode(texture: dotTexture, size: CGSize(width: 7, height: 7))
            dot.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.2)
            dot.zPosition = Layer.show
            board.addChild(dot)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let reach = CGFloat.random(in: 8...26)
            let fly = SKAction.moveBy(x: cos(angle) * reach, y: sin(angle) * reach + 6, duration: 0.45)
            fly.timingMode = .easeOut
            dot.run(.sequence([.group([fly, .scale(to: 0.1, duration: 0.45)]), .removeFromParent()]))
        }
    }

    private func leaves(at cell: Int, count: Int) {
        let bed = model.level.beds[cell]
        guard bed >= 0 else { return }
        let center = geometry.center(cell)
        for index in 0..<count {
            let size = CGFloat.random(in: 8...16)
            let leaf = SKSpriteNode(texture: leafTexture, size: CGSize(width: size, height: size * 0.6))
            leaf.color = index % 3 == 0 ? UIColor(hex: 0x6CC34C) : UIColor(hex: model.plants[bed].hex)
            leaf.colorBlendFactor = 1
            leaf.position = CGPoint(x: center.x, y: center.y - geometry.cell * 0.2)
            leaf.zPosition = Layer.show
            board.addChild(leaf)
            let time = TimeInterval.random(in: 0.7...1.2)
            let sideways = CGFloat.random(in: -70...70)
            let up = SKAction.moveBy(x: sideways * 0.6, y: CGFloat.random(in: 20...60), duration: time * 0.4)
            up.timingMode = .easeOut
            let down = SKAction.moveBy(x: sideways * 0.4, y: -CGFloat.random(in: 40...80), duration: time * 0.6)
            down.timingMode = .easeIn
            leaf.run(.sequence([
                .group([
                    .sequence([up, down]),
                    .rotate(byAngle: CGFloat.random(in: -5...5), duration: time),
                    .sequence([.wait(forDuration: time * 0.6), .fadeOut(withDuration: time * 0.4)])
                ]),
                .removeFromParent()
            ]))
        }
    }

    private static func dotImage(isLeaf: Bool) -> UIImage {
        let size = CGSize(width: 32, height: isLeaf ? 20 : 32)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            if isLeaf {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: 10))
                path.addQuadCurve(to: CGPoint(x: 32, y: 10), controlPoint: CGPoint(x: 16, y: -8))
                path.addQuadCurve(to: CGPoint(x: 0, y: 10), controlPoint: CGPoint(x: 16, y: 28))
                path.fill()
            } else {
                UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            }
        }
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

    private func cellIndex(of touch: UITouch) -> Int? {
        return geometry.index(at: touch.location(in: board))
    }

    /// Acts on touch down. The second tap within 280 ms on the same cell moves a hedgehog in.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let cell = cellIndex(of: touch) else { return }
        let isSecond: Bool
        if let last = lastTap, last.cell == cell, touch.timestamp - last.time < 0.28 {
            isSecond = true
        } else {
            isSecond = false
        }
        lastTap = isSecond ? nil : (cell: cell, time: touch.timestamp)
        if model.state.cells[cell] == .hedgehog { hop(cell) }
        let result = model.touchDown(cell, isSecondTap: isSecond)
        drag = result.canDrag ? (removes: result.removes, seen: Set([cell])) : nil
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var current = drag, let touch = touches.first else { return }
        // Fast fingers skip cells, so all points since the last frame are used.
        for point in event?.coalescedTouches(for: touch) ?? [touch] {
            guard let cell = cellIndex(of: point), current.seen.insert(cell).inserted else { continue }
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
