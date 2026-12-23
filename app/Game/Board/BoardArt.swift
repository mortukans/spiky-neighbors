import SpriteKit
import UIKit

/// The textures of one board, made and loaded before the board opens, so the first "Ouch!" has no hitch.
///
/// Only the faces of the hedgehogs that live on this board are loaded (01-DEVELOPER-AGENT.md section 6).
/// Pictures the code draws itself (shadow, fog with its question mark, particles) are made once here and shared by
/// every sprite, so SpriteKit can draw all sprites of one kind in one batch.
@MainActor
final class BoardArt {
    let shadow: SKTexture
    let tile: SKTexture
    let fog: SKTexture
    let dot: SKTexture
    let leaf: SKTexture

    private var named: [String: SKTexture] = [:]

    init(displayFontName: String) {
        shadow = BoardPainter.shadow()
        tile = BoardPainter.tile()
        fog = BoardPainter.fogCloud(fontName: displayFontName)
        dot = BoardPainter.particle(isLeaf: false)
        leaf = BoardPainter.particle(isLeaf: true)
    }

    func texture(_ name: String) -> SKTexture {
        if let known = named[name] { return known }
        let made = SKTexture(imageNamed: name)
        named[name] = made
        return made
    }

    /// Everything this board can show: its plants, pebbles, the ball, the nose, and three faces of each hedgehog.
    static func names(for model: BoardModel) -> [String] {
        var names = ["pebble", "ball", "sniff"]
        names += Set(model.plants).map { $0.assetName }
        var who = Set<Neighbor>()
        for cell in model.level.solution { who.insert(model.neighbor(at: cell)) }
        // A wrong spot shows the neighbor the cell would have had, which can be anybody of the cast.
        for cell in 0..<model.level.cellCount where !model.level.sleepers.contains(cell) {
            who.insert(model.neighbor(at: cell))
        }
        for neighbor in who {
            names += [neighbor.assetName(.idle), neighbor.assetName(.happy), neighbor.assetName(.ouch)]
        }
        return names
    }

    /// Loads the pictures into memory off the main thread. Call before the scene is shown.
    func preload(for model: BoardModel) async {
        let textures = BoardArt.names(for: model).map { texture($0) } + [shadow, tile, fog, dot, leaf]
        // SKTexture.preload can take very long, or never call back, on a slow device or a simulator without a GPU.
        // The board never waits more than 1.5 s for it: a texture that is not ready yet loads when it is first drawn.
        let once = ResumeOnce()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            SKTexture.preload(textures) {
                DispatchQueue.main.async { once.run { done.resume() } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                once.run { done.resume() }
            }
        }
    }
}

/// Runs its block the first time only. Used on the main queue.
private final class ResumeOnce: @unchecked Sendable {
    private var hasRun = false

    func run(_ block: () -> Void) {
        guard !hasRun else { return }
        hasRun = true
        block()
    }
}

/// 60 particle sprites made once and used again and again (01-DEVELOPER-AGENT.md section 6).
@MainActor
final class ParticlePool {
    private var free: [SKSpriteNode] = []

    init(parent: SKNode, count: Int = 60, zPosition: CGFloat) {
        for _ in 0..<count {
            let node = SKSpriteNode()
            node.isHidden = true
            node.zPosition = zPosition
            parent.addChild(node)
            free.append(node)
        }
    }

    /// A ready sprite, or nil when all 60 are flying (then the effect simply has fewer particles).
    func take(_ texture: SKTexture, size: CGSize, color: UIColor? = nil) -> SKSpriteNode? {
        guard let node = free.popLast() else { return nil }
        // Scale first: a used sprite still has the scale of its last flight, and SpriteKit reads `size` through it.
        // The other way round a crumb that ended at 0.1 came back ten times too big.
        node.setScale(1)
        node.zRotation = 0
        node.texture = texture
        node.size = size
        node.alpha = 1
        if let color = color {
            node.color = color
            node.colorBlendFactor = 1
        } else {
            node.colorBlendFactor = 0
        }
        node.isHidden = false
        return node
    }

    /// Runs the flight and gives the sprite back afterwards.
    func fly(_ node: SKSpriteNode, _ action: SKAction) {
        node.run(.sequence([action, .run { [weak self, weak node] in
            guard let self = self, let node = node else { return }
            node.removeAllActions()
            node.isHidden = true
            self.free.append(node)
        }]))
    }
}
