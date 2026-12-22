import SpriteKit
import UIKit

/// Colours of one garden, tokens.json "world".
struct WorldColors {
    let frame: UIColor
    let frameHigh: UIColor
    let frameLow: UIColor
    let soil: UIColor

    init(theme: Theme, chapter: Chapter) {
        let path = "world.\(chapter.assetName)"
        frame = theme.uiColor(path: "\(path).frame") ?? .brown
        frameHigh = theme.uiColor(path: "\(path).frameHi") ?? .brown
        frameLow = theme.uiColor(path: "\(path).frameLo") ?? .black
        soil = theme.uiColor(path: "\(path).soil") ?? .black
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255,
            alpha: 1
        )
    }

    /// 0 keeps this colour, 1 gives the other one.
    func mixed(with other: UIColor, _ amount: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount, blue: b1 + (b2 - b1) * amount, alpha: 1)
    }
}

/// Where things are on the board. The origin is the middle of the board, y goes up (SpriteKit).
struct BoardGeometry {
    let side: CGFloat
    let n: Int
    /// Wooden rim.
    let margin: CGFloat = 18

    var cell: CGFloat { return (side - 2 * margin) / CGFloat(n) }

    func center(_ index: Int) -> CGPoint {
        let col = CGFloat(index % n)
        let row = CGFloat(index / n)
        return CGPoint(
            x: -side / 2 + margin + (col + 0.5) * cell,
            y: side / 2 - margin - (row + 0.5) * cell
        )
    }

    func index(at point: CGPoint) -> Int? {
        let col = Int(((point.x + side / 2 - margin) / cell).rounded(.down))
        let row = Int(((side / 2 - margin - point.y) / cell).rounded(.down))
        guard col >= 0, row >= 0, col < n, row < n else { return nil }
        return row * n + col
    }
}

/// Draws the parts of the board that do not move into one picture: rim, soil, beds, dashed lines, ponds.
/// Redraw it only when the fog changes or "Stronger bed lines" is switched. Port of `makeBase` in board.js.
enum BoardPainter {

    static func base(
        level: SpikyLevel,
        plants: [Plant],
        fogged: [Bool],
        world: WorldColors,
        geometry: BoardGeometry,
        strongLines: Bool
    ) -> SKTexture {
        let side = geometry.side
        let size = CGSize(width: side, height: side + 6)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            let cg = context.cgContext
            drawRim(cg, side: side, world: world)
            drawBeds(cg, level: level, plants: plants, fogged: fogged, geometry: geometry)
            drawLines(cg, level: level, fogged: fogged, geometry: geometry, strong: strongLines)
            drawPonds(level: level, geometry: geometry)
        }
        return SKTexture(image: image)
    }

    private static func rounded(_ rect: CGRect, _ radius: CGFloat) -> UIBezierPath {
        return UIBezierPath(roundedRect: rect, cornerRadius: radius)
    }

    /// Light and dark specks of earth, one tile that repeats. Port of `grainTile` in board.js (drawn there at 75%).
    /// Made once: the board is redrawn while fog lifts, and thousands of ovals would cost a frame.
    private static let grain: UIImage = {
        let side: CGFloat = 192
        var random = SeededRandom(seed: 3)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let cg = context.cgContext
            for _ in 0..<520 {
                let x = CGFloat(random.nextDouble()) * side
                let y = CGFloat(random.nextDouble()) * side
                let r = 1 + CGFloat(random.nextDouble()) * 3.2
                let isDark = random.nextDouble() < 0.55
                let strength = CGFloat(random.nextDouble())
                let color = isDark
                    ? UIColor(red: 0.24, green: 0.1, blue: 0.04, alpha: (0.05 + strength * 0.08) * 0.75)
                    : UIColor(white: 1, alpha: (0.10 + strength * 0.16) * 0.75)
                cg.setFillColor(color.cgColor)
                // Also drawn past the edges, so the tile has no seam.
                for shiftX in [0, side, -side] {
                    for shiftY in [0, side, -side] {
                        cg.fillEllipse(in: CGRect(x: x + shiftX - r, y: y + shiftY - r * 0.7, width: r * 2, height: r * 1.4))
                    }
                }
            }
        }
    }()

    private static func drawRim(_ cg: CGContext, side: CGFloat, world: WorldColors) {
        world.frameLow.setFill()
        rounded(CGRect(x: 1, y: 5, width: side - 2, height: side), 24).fill()

        cg.saveGState()
        let face = rounded(CGRect(x: 1, y: 1, width: side - 2, height: side - 4), 24)
        face.addClip()
        let colors = [world.frameHigh.cgColor, world.frame.cgColor, world.frame.mixed(with: world.frameLow, 0.35).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.12, 1]) {
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: side), options: [])
        }
        // Wood grain on the rim.
        var random = SeededRandom(seed: 9)
        cg.setLineWidth(1)
        for _ in 0..<26 {
            let isUpright = random.nextDouble() < 0.5
            let along = CGFloat(random.nextDouble()) * side
            let isNear = random.nextDouble() < 0.5
            let depth = CGFloat(random.nextDouble()) * 12
            let across = isNear ? depth + 1 : side - 4 - depth
            let length = 30 + CGFloat(random.nextDouble()) * 50
            let bend = CGFloat(random.nextDouble()) * 2
            cg.setStrokeColor(world.frameLow.withAlphaComponent(0.10 + CGFloat(random.nextDouble()) * 0.14).cgColor)
            if isUpright {
                cg.move(to: CGPoint(x: across, y: along))
                cg.addLine(to: CGPoint(x: across + bend, y: along + length))
            } else {
                cg.move(to: CGPoint(x: along, y: across))
                cg.addLine(to: CGPoint(x: along + length, y: across + bend))
            }
            cg.strokePath()
        }
        cg.restoreGState()

        UIColor.white.withAlphaComponent(0.55).setStroke()
        let shine = rounded(CGRect(x: 2.6, y: 2.4, width: side - 5.2, height: side - 8), 22)
        shine.lineWidth = 1.6
        shine.stroke()

        // A wooden peg in every corner.
        for peg in [CGPoint(x: 11, y: 11), CGPoint(x: side - 11, y: 11), CGPoint(x: 11, y: side - 13), CGPoint(x: side - 11, y: side - 13)] {
            cg.setFillColor(UIColor.black.withAlphaComponent(0.25).cgColor)
            cg.fillEllipse(in: CGRect(x: peg.x - 3.4, y: peg.y - 2.4, width: 6.8, height: 6.8))
            cg.setFillColor(world.frameHigh.cgColor)
            cg.fillEllipse(in: CGRect(x: peg.x - 3, y: peg.y - 3, width: 6, height: 6))
            cg.setFillColor(UIColor.white.withAlphaComponent(0.8).cgColor)
            cg.fillEllipse(in: CGRect(x: peg.x - 2, y: peg.y - 2, width: 2, height: 2))
        }

        world.frameLow.mixed(with: .black, 0.25).setFill()
        rounded(CGRect(x: 13, y: 13, width: side - 26, height: side - 26), 15).fill()
        world.soil.setFill()
        rounded(CGRect(x: 13, y: 16, width: side - 26, height: side - 29), 14).fill()
    }

    /// The bed a cell shows: -9 for fog.
    private static func shown(_ level: SpikyLevel, _ fogged: [Bool], _ cell: Int) -> Int {
        return fogged[cell] ? -9 : level.beds[cell]
    }

    /// One bed is the union of its cells. Only outer corners are round and only outer edges keep a gap.
    static func bedPath(
        _ id: Int,
        level: SpikyLevel,
        fogged: [Bool],
        geometry: BoardGeometry,
        shift: CGFloat
    ) -> CGPath {
        let n = level.n
        let cell = geometry.cell
        let gap = max(1.3, cell * 0.032)
        let radius = cell * 0.27
        let path = CGMutablePath()
        for index in 0..<level.cellCount where shown(level, fogged, index) == id {
            let row = index / n
            let col = index % n
            let up = row > 0 && shown(level, fogged, index - n) == id
            let down = row < n - 1 && shown(level, fogged, index + n) == id
            let left = col > 0 && shown(level, fogged, index - 1) == id
            let right = col < n - 1 && shown(level, fogged, index + 1) == id
            let x0 = geometry.margin + CGFloat(col) * cell + (left ? -0.35 : gap)
            let x1 = geometry.margin + CGFloat(col + 1) * cell - (right ? -0.35 : gap)
            let y0 = geometry.margin + CGFloat(row) * cell + (up ? -0.35 : gap) + shift
            let y1 = geometry.margin + CGFloat(row + 1) * cell - (down ? -0.35 : gap) + shift
            let r1 = !up && !left ? radius : 0
            let r2 = !up && !right ? radius : 0
            let r3 = !down && !right ? radius : 0
            let r4 = !down && !left ? radius : 0
            path.move(to: CGPoint(x: x0 + r1, y: y0))
            path.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y1), radius: r2)
            path.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x0, y: y1), radius: r3)
            path.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y0), radius: r4)
            path.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x1, y: y0), radius: r1)
            path.closeSubpath()
        }
        return path
    }

    private static func drawBeds(
        _ cg: CGContext,
        level: SpikyLevel,
        plants: [Plant],
        fogged: [Bool],
        geometry: BoardGeometry
    ) {
        let n = level.n
        let cell = geometry.cell
        let lip = max(2.5, cell * 0.07)
        let ids = Set((0..<level.cellCount).map { shown(level, fogged, $0) })
        for id in ids.sorted() {
            let color: UIColor
            if id == -9 {
                color = UIColor(hex: 0xAEB9D6)
            } else if id < 0 {
                color = UIColor(hex: 0x79C25A)
            } else {
                color = UIColor(hex: plants[id].hex)
            }
            // dark lip, then the edge, then the lit surface a little higher
            cg.setFillColor(color.mixed(with: UIColor(hex: 0x3A1636), 0.52).cgColor)
            cg.addPath(bedPath(id, level: level, fogged: fogged, geometry: geometry, shift: lip * 0.55))
            cg.fillPath()
            cg.setFillColor(color.mixed(with: UIColor(hex: 0x4A1C2C), 0.16).cgColor)
            cg.addPath(bedPath(id, level: level, fogged: fogged, geometry: geometry, shift: 0))
            cg.fillPath()

            cg.saveGState()
            cg.addPath(bedPath(id, level: level, fogged: fogged, geometry: geometry, shift: -lip * 0.3))
            cg.clip()
            cg.setFillColor(color.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: geometry.side, height: geometry.side))
            for index in 0..<level.cellCount where shown(level, fogged, index) == id {
                let isLight = (index % n + index / n) % 2 == 1
                let tint = isLight ? UIColor.white.withAlphaComponent(0.17) : UIColor(red: 0.31, green: 0.12, blue: 0.08, alpha: 0.045)
                let square = CGRect(
                    x: geometry.margin + CGFloat(index % n) * cell,
                    y: geometry.margin + CGFloat(index / n) * cell - 4,
                    width: cell,
                    height: cell + 4
                )
                cg.setFillColor(tint.cgColor)
                cg.fill(square)
            }
            // Earth grain. No darker tile here: only spots that are ruled out get one (BoardScene.setPebble).
            var y: CGFloat = 0
            while y < geometry.side {
                var x: CGFloat = 0
                while x < geometry.side {
                    grain.draw(at: CGPoint(x: x, y: y))
                    x += grain.size.width
                }
                y += grain.size.height
            }
            cg.restoreGState()
        }
    }

    private static func drawLines(
        _ cg: CGContext,
        level: SpikyLevel,
        fogged: [Bool],
        geometry: BoardGeometry,
        strong: Bool
    ) {
        let n = level.n
        let cell = geometry.cell
        let soft = CGMutablePath()
        let hard = CGMutablePath()
        for index in 0..<level.cellCount {
            let x = geometry.margin + CGFloat(index % n) * cell
            let y = geometry.margin + CGFloat(index / n) * cell
            if index % n < n - 1 {
                let isSame = shown(level, fogged, index) == shown(level, fogged, index + 1)
                if isSame && level.beds[index] >= 0 {
                    soft.move(to: CGPoint(x: x + cell, y: y + cell * 0.16))
                    soft.addLine(to: CGPoint(x: x + cell, y: y + cell * 0.84))
                } else if !isSame {
                    hard.move(to: CGPoint(x: x + cell, y: y + 2))
                    hard.addLine(to: CGPoint(x: x + cell, y: y + cell - 2))
                }
            }
            if index / n < n - 1 {
                let isSame = shown(level, fogged, index) == shown(level, fogged, index + n)
                if isSame && level.beds[index] >= 0 {
                    soft.move(to: CGPoint(x: x + cell * 0.16, y: y + cell))
                    soft.addLine(to: CGPoint(x: x + cell * 0.84, y: y + cell))
                } else if !isSame {
                    hard.move(to: CGPoint(x: x + 2, y: y + cell))
                    hard.addLine(to: CGPoint(x: x + cell - 2, y: y + cell))
                }
            }
        }
        cg.saveGState()
        cg.setLineWidth(1)
        cg.setLineDash(phase: 0, lengths: [3, 3])
        cg.setStrokeColor(UIColor(red: 0.27, green: 0.1, blue: 0.08, alpha: 0.17).cgColor)
        cg.addPath(soft)
        cg.strokePath()
        cg.restoreGState()
        if strong {
            cg.setLineWidth(2.6)
            cg.setLineCap(.round)
            cg.setStrokeColor(UIColor(red: 0.2, green: 0.06, blue: 0.08, alpha: 0.85).cgColor)
            cg.addPath(hard)
            cg.strokePath()
        }
    }

    private static func drawPonds(level: SpikyLevel, geometry: BoardGeometry) {
        guard let pond = UIImage(named: "pond") else { return }
        let cell = geometry.cell
        for index in 0..<level.cellCount where level.beds[index] < 0 {
            let x = geometry.margin + CGFloat(index % level.n) * cell
            let y = geometry.margin + CGFloat(index / level.n) * cell
            pond.draw(in: CGRect(x: x, y: y, width: cell, height: cell).insetBy(dx: -cell * 0.01, dy: -cell * 0.01))
        }
    }

    /// The hose as one picture: white edge, blue rubber, yellow stripes, shine. Port of `makeHose`.
    static func hose(level: SpikyLevel, geometry: BoardGeometry) -> SKTexture? {
        guard level.hose.count > 1 else { return nil }
        let cell = geometry.cell
        let half = geometry.side / 2
        // to picture coordinates, y down, a little below the middle so the hedgehogs stand on it
        var points = level.hose.map { index -> CGPoint in
            let p = geometry.center(index)
            return CGPoint(x: p.x + half, y: half - p.y + cell * 0.26)
        }
        points[0] = extended(points[0], awayFrom: points[1], cell: cell)
        let last = points.count - 1
        points[last] = extended(points[last], awayFrom: points[last - 1], cell: cell)

        func line(shift: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: points[0].x, y: points[0].y + shift))
            for i in 1..<points.count {
                let here = CGPoint(x: points[i].x, y: points[i].y + shift)
                if i < last {
                    let next = CGPoint(x: points[i + 1].x, y: points[i + 1].y + shift)
                    path.addArc(tangent1End: here, tangent2End: next, radius: cell * 0.34)
                } else {
                    path.addLine(to: here)
                }
            }
            return path
        }

        let width = max(7, cell * 0.19)
        let layers: [(shift: CGFloat, factor: CGFloat, color: UIColor)] = [
            (width * 0.55, 1.5, UIColor(red: 0.2, green: 0.06, blue: 0.08, alpha: 0.3)),
            (0, 1.62, UIColor.white.withAlphaComponent(0.92)),
            (0, 1.2, UIColor(hex: 0x14306E)),
            (-width * 0.06, 0.88, UIColor(hex: 0x2563D8)),
            (-width * 0.16, 0.5, UIColor(hex: 0x5B9BFF))
        ]
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: geometry.side, height: geometry.side))
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.setLineJoin(.round)
            cg.setLineCap(.round)
            for layer in layers {
                cg.setLineWidth(width * layer.factor)
                cg.setStrokeColor(layer.color.cgColor)
                cg.addPath(line(shift: layer.shift))
                cg.strokePath()
            }
            cg.saveGState()
            cg.setLineCap(.butt)
            cg.setLineDash(phase: 0, lengths: [width * 0.22, width * 0.9])
            cg.setLineWidth(width * 0.88)
            cg.setStrokeColor(UIColor(hex: 0xFFD23F).cgColor)
            cg.addPath(line(shift: -width * 0.04))
            cg.strokePath()
            cg.restoreGState()
            cg.setLineWidth(width * 0.15)
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.75).cgColor)
            cg.addPath(line(shift: -width * 0.24))
            cg.strokePath()

            if let tap = UIImage(named: "tap") {
                let size = cell * 0.66
                tap.draw(in: CGRect(x: points[0].x - size / 2, y: points[0].y - cell * 0.1 - size / 2, width: size, height: size))
            }
            if let nozzle = UIImage(named: "nozzle") {
                let size = cell * 0.58
                let end = points[last]
                let before = points[last - 1]
                cg.saveGState()
                cg.translateBy(x: end.x, y: end.y)
                cg.rotate(by: atan2((end.y - before.y).rounded(), (end.x - before.x).rounded()))
                nozzle.draw(in: CGRect(x: cell * 0.1 - size / 2, y: -size / 2, width: size, height: size))
                cg.restoreGState()
            }
        }
        return SKTexture(image: image)
    }

    private static func extended(_ point: CGPoint, awayFrom other: CGPoint, cell: CGFloat) -> CGPoint {
        func sign(_ value: CGFloat) -> CGFloat {
            let whole = value.rounded()
            return whole > 0 ? 1 : (whole < 0 ? -1 : 0)
        }
        return CGPoint(
            x: point.x + sign(point.x - other.x) * cell * 0.22,
            y: point.y + sign(point.y - other.y) * cell * 0.12
        )
    }
}

// MARK: Pictures for the scene (no SKShapeNode per cell, see 01-DEVELOPER-AGENT.md section 6)

extension BoardPainter {

    /// Picture coordinates of a cell (y down, origin at the top left of a side x side picture).
    static func rect(_ index: Int, geometry: BoardGeometry) -> CGRect {
        let cell = geometry.cell
        return CGRect(
            x: geometry.margin + CGFloat(index % geometry.n) * cell,
            y: geometry.margin + CGFloat(index / geometry.n) * cell,
            width: cell,
            height: cell
        )
    }

    /// The dimmed board of an open hint: everything that is not part of the reason or the result goes dark.
    static func hintShade(level: SpikyLevel, lit: Set<Int>, geometry: BoardGeometry) -> SKTexture {
        let side = geometry.side
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor(red: 0.15, green: 0.05, blue: 0.16, alpha: 0.52).cgColor)
            for index in 0..<level.cellCount where !lit.contains(index) {
                cg.fill(rect(index, geometry: geometry).insetBy(dx: -0.4, dy: -0.4))
            }
        }
        return SKTexture(image: image)
    }

    /// The frames of an open hint. White frames: the cells that give the reason. Result cells: a green frame with a
    /// tick (somebody moves in) or a red frame with a cross (pebbles). The shape says the same as the colour.
    static func hintFrames(outlined: [Int], targets: [Int], isGood: Bool, geometry: BoardGeometry) -> SKTexture {
        let side = geometry.side
        let cell = geometry.cell
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let cg = context.cgContext
            cg.setLineJoin(.round)
            cg.setLineCap(.round)
            for index in outlined where !targets.contains(index) {
                let box = rect(index, geometry: geometry).insetBy(dx: 2.5, dy: 2.5)
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(3)
                cg.addPath(UIBezierPath(roundedRect: box, cornerRadius: cell * 0.22).cgPath)
                cg.strokePath()
            }
            let color = isGood ? UIColor(hex: 0x2FA63A) : UIColor(hex: 0xE2384F)
            for index in targets {
                let box = rect(index, geometry: geometry).insetBy(dx: 3, dy: 3)
                let frame = UIBezierPath(roundedRect: box, cornerRadius: cell * 0.22)
                cg.setFillColor(color.withAlphaComponent(0.3).cgColor)
                cg.addPath(frame.cgPath)
                cg.fillPath()
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(7)
                cg.addPath(frame.cgPath)
                cg.strokePath()
                cg.setStrokeColor(color.cgColor)
                cg.setLineWidth(4)
                cg.addPath(frame.cgPath)
                cg.strokePath()

                let mid = CGPoint(x: box.midX, y: box.midY)
                let arm = cell * 0.17
                let mark = CGMutablePath()
                if isGood {
                    mark.move(to: CGPoint(x: mid.x - arm, y: mid.y + arm * 0.05))
                    mark.addLine(to: CGPoint(x: mid.x - arm * 0.25, y: mid.y + arm * 0.8))
                    mark.addLine(to: CGPoint(x: mid.x + arm * 1.05, y: mid.y - arm * 0.75))
                } else {
                    mark.move(to: CGPoint(x: mid.x - arm, y: mid.y - arm))
                    mark.addLine(to: CGPoint(x: mid.x + arm, y: mid.y + arm))
                    mark.move(to: CGPoint(x: mid.x + arm, y: mid.y - arm))
                    mark.addLine(to: CGPoint(x: mid.x - arm, y: mid.y + arm))
                }
                let width = max(3, cell * 0.09)
                cg.setStrokeColor(color.mixed(with: .black, 0.35).cgColor)
                cg.setLineWidth(width + 3)
                cg.addPath(mark)
                cg.strokePath()
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(width)
                cg.addPath(mark)
                cg.strokePath()
            }
        }
        return SKTexture(image: image)
    }

    /// Soft light over one finished bed.
    static func bedGlow(level: SpikyLevel, bed: Int, fogged: [Bool], geometry: BoardGeometry) -> SKTexture {
        let side = geometry.side
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor(red: 1, green: 0.98, blue: 0.84, alpha: 1).cgColor)
            cg.addPath(bedPath(bed, level: level, fogged: fogged, geometry: geometry, shift: 0))
            cg.fillPath()
        }
        return SKTexture(image: image)
    }

    /// The soft shadow under every hedgehog. One picture for all of them.
    static func shadow() -> SKTexture {
        let size = CGSize(width: 64, height: 22)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let colors = [
                UIColor(red: 0.24, green: 0.07, blue: 0.1, alpha: 0.42).cgColor,
                UIColor(red: 0.24, green: 0.07, blue: 0.1, alpha: 0).cgColor
            ] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.35, 1]) else { return }
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.scaleBy(x: 1, y: size.height / size.width)
            cg.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: size.width / 2, options: [])
        }
        return SKTexture(image: image)
    }

    /// The darker rounded tile under a pebble: this spot is ruled out. White, tinted and faded by the scene.
    static func tile() -> SKTexture {
        let size = CGSize(width: 64, height: 64)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 16).fill()
        }
        return SKTexture(image: image)
    }

    /// The fog cloud with its question mark, drawn once and shared by every fogged cell.
    static func fogCloud(fontName: String) -> SKTexture {
        let size = CGSize(width: 96, height: 96)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIImage(named: "fog")?.draw(in: CGRect(origin: .zero, size: size))
            let font = UIFont(name: fontName, size: 30) ?? UIFont.systemFont(ofSize: 30, weight: .black)
            let text = NSAttributedString(string: "?", attributes: [.font: font, .foregroundColor: UIColor(hex: 0x6A78A8)])
            let box = text.size()
            text.draw(at: CGPoint(x: (size.width - box.width) / 2, y: size.height * 0.56 - box.height / 2))
        }
        return SKTexture(image: image)
    }

    /// Particles: a round dot and a leaf, white so they can be tinted.
    static func particle(isLeaf: Bool) -> SKTexture {
        let size = CGSize(width: 32, height: isLeaf ? 20 : 32)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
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
        return SKTexture(image: image)
    }
}
