import XCTest

/// Talks to Scripts/review-host.sh, which runs on the Mac next to the simulator: start and stop a recording, take a
/// picture, install the app again. A simulator process may write to /tmp of the Mac.
final class ReviewHost {
    static let folder = URL(fileURLWithPath: "/tmp/sn-review")
    private var number = 0
    private var recordStart = Date()
    private var recordName: String?
    private var lines: [String] = []

    @discardableResult
    func run(_ verb: String, _ argument: String = "", timeout: Double = 90) -> Bool {
        number += 1
        let id = "\(ProcessInfo.processInfo.processIdentifier)-\(number)"
        let temporary = Self.folder.appendingPathComponent("cmd.tmp")
        let command = Self.folder.appendingPathComponent("cmd")
        let answer = Self.folder.appendingPathComponent("done-\(id)")
        try? "\(id) \(verb) \(argument)\n".write(to: temporary, atomically: true, encoding: .utf8)
        try? FileManager.default.moveItem(at: temporary, to: command)
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if FileManager.default.fileExists(atPath: answer.path) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        print("REVIEW host did not answer: \(verb) \(argument)")
        return false
    }

    func record(_ name: String) {
        run("rec", name)
        recordStart = Date()
        recordName = name
        lines = []
        mark("recording starts")
    }

    func stop() {
        guard let name = recordName else { return }
        mark("recording ends")
        run("stop")
        try? lines.joined(separator: "\n").write(
            to: Self.folder.appendingPathComponent("video/\(name).txt"), atomically: true, encoding: .utf8)
        recordName = nil
    }

    func mark(_ what: String) {
        let seconds = Int(Date().timeIntervalSince(recordStart))
        let line = String(format: "%d:%02d %@", seconds / 60, seconds % 60, what)
        lines.append(line)
        print("REVIEW \(recordName ?? "-") \(line)")
    }

    func picture(_ title: String) {
        let name = title.replacingOccurrences(of: " ", with: "-")
        run("shot", name)
        mark("picture \(name).png")
    }

    func note(_ line: String) {
        print("REVIEW-RESULT \(line)")
        mark(line)
        let file = Self.folder.appendingPathComponent("results.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + line + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}

/// The app has endless animations (breathing, swaying), so XCTest's "wait until the app is idle" would hold every
/// touch for a minute. This switches that wait off, in the test process only.
enum NoIdleWait {
    static let once: Void = {
        guard let type = NSClassFromString("XCUIApplicationProcess") else { return }
        let one = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")
        if let method = class_getInstanceMethod(type, one) {
            let empty: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
            method_setImplementation(method, imp_implementationWithBlock(empty))
        }
        let two = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        if let method = class_getInstanceMethod(type, two) {
            let empty: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
            method_setImplementation(method, imp_implementationWithBlock(empty))
        }
    }()
}

struct ReviewLevel: Decodable {
    let id: Int
    let n: Int
    let k: Int
    let b: String
    let s: [Int]
    let q: [Int]
}

private struct ReviewLevelFile: Decodable {
    let levels: [ReviewLevel]
}

/// What VoiceOver reads for one spot: "Row 3, column 4, Tulip bed, empty".
struct Spot {
    let row: Int
    let column: Int
    let bed: String
    let what: String
}

class ReviewCase: XCTestCase {
    let app = XCUIApplication()
    let host = ReviewHost()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private static let levels: [ReviewLevel] = {
        guard let url = Bundle(for: ReviewCase.self).url(forResource: "levels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ReviewLevelFile.self, from: data) else { return [] }
        return file.levels
    }()

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        _ = NoIdleWait.once
    }

    override func tearDown() {
        host.stop()
        app.terminate()
        super.tearDown()
    }

    // MARK: Start

    func launch(_ arguments: [String] = []) {
        app.launchArguments = ["-showtouches", "-reviewprobe"] + arguments
        app.launch()
    }

    /// A player who has finished everything before `level`, on Home.
    func launchHome(at level: Int, coins: Int = 1_240) {
        launch(["-reviewstart", String(level), "-reviewcoins", String(coins)])
        _ = waitFor("Quick Game", 40)
        // A question of an earlier test can still be open.
        for _ in 0..<2 where answerAlert() { pause(0.5) }
        pause(1)
    }

    func pause(_ seconds: Double) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // MARK: Find and tap

    func button(_ label: String) -> XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", label, label + ",", label + "  +")).firstMatch
    }

    /// A button, or a link with that name (Terms and Privacy on the pass screen).
    func control(_ label: String) -> XCUIElement {
        let normal = button(label)
        if normal.exists { return normal }
        let link = app.links[label].firstMatch
        return link.exists ? link : normal
    }

    func text(_ start: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    func waitFor(_ label: String, _ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if control(label).exists { return true }
            pause(0.25)
        } while Date() < end
        return false
    }

    func waitForText(_ start: String, _ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if text(start).exists { return true }
            pause(0.25)
        } while Date() < end
        return false
    }

    /// Real touch in the middle of the button. Writes into the index whether it was there.
    @discardableResult
    func tap(_ label: String, wait seconds: Double = 8, then after: Double = 1.2) -> Bool {
        guard waitFor(label, seconds) else {
            host.mark("NOT FOUND: button \"\(label)\"")
            return false
        }
        guard let target = place(of: control(label)) else {
            host.mark("GONE: button \"\(label)\"")
            return false
        }
        host.mark("tap \"\(label)\"")
        touch(target)
        pause(after)
        return true
    }

    /// The place of an element, or nil when it has gone in the meantime (`.frame` would end the test).
    func place(of element: XCUIElement) -> CGPoint? {
        guard let copy = try? element.snapshot() else { return nil }
        let frame: CGRect = copy.frame
        return frame.width > 0 ? CGPoint(x: frame.midX, y: frame.midY) : nil
    }

    func point(_ place: CGPoint) -> XCUICoordinate {
        return app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: place.x, dy: place.y))
    }

    func touch(_ place: CGPoint) {
        if !DirectTouch.taps([.init(place: place, time: 0)]) { point(place).tap() }
    }

    /// Two taps 0.15 s apart, as a thumb does it (the game allows 0.28 s).
    func doubleTouch(_ place: CGPoint) {
        if !DirectTouch.taps([.init(place: place, time: 0), .init(place: place, time: 0.15)]) { point(place).doubleTap() }
    }

    func swipeUp(from: CGFloat = 0.75, to: CGFloat = 0.3) {
        // 390 x 844 points, the only phone of the recordings.
        if !DirectTouch.drag([CGPoint(x: 195, y: 844 * from), CGPoint(x: 195, y: 844 * to)], seconds: 0.35) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        pause(0.8)
    }

    // MARK: The board

    static func level(_ number: Int) -> ReviewLevel {
        return levels[number - 1]
    }

    /// Middle of every spot, from the size of the board on the screen (BoardGeometry: rim 18 pt).
    func spots(_ n: Int) -> [CGPoint] {
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Row 1, column 1,'")).firstMatch
        let last = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Row \(n), column \(n),")).firstMatch
        guard first.waitForExistence(timeout: 30) else { return [] }
        let one = first.frame
        let two = last.frame
        print("REVIEW-RESULT VoiceOver frame of the first spot \(one), of the last spot \(two)")
        if abs(one.midX - two.midX) > 20 {
            let stepX = (two.midX - one.midX) / CGFloat(n - 1)
            let stepY = (two.midY - one.midY) / CGFloat(n - 1)
            return (0..<n * n).map { CGPoint(x: one.midX + CGFloat($0 % n) * stepX, y: one.midY + CGFloat($0 / n) * stepY) }
        }
        // Every spot answers with the frame of the whole board.
        let side = one.width
        let cell = (side - 36) / CGFloat(n)
        let top = one.midY - side / 2 + 18
        return (0..<n * n).map {
            CGPoint(x: one.minX + 18 + (CGFloat($0 % n) + 0.5) * cell, y: top + (CGFloat($0 / n) + 0.5) * cell)
        }
    }

    /// Reads the whole board as VoiceOver would. Empty when there is no board.
    func read() -> [Spot] {
        guard let tree = try? app.snapshot() else { return [] }
        var found: [Spot] = []
        func walk(_ node: XCUIElementSnapshot) {
            let parts = node.label.components(separatedBy: ", ")
            if parts.count == 4, parts[0].hasPrefix("Row "), parts[1].hasPrefix("column "),
               let row = Int(parts[0].dropFirst(4)), let column = Int(parts[1].dropFirst(7)) {
                found.append(Spot(row: row - 1, column: column - 1, bed: parts[2], what: parts[3]))
            }
            node.children.forEach(walk)
        }
        walk(tree)
        return found.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    }

    /// The only answer of a board that is not in levels.json (Daily Garden, Quick Game), from what is on the screen.
    func answer(_ board: [Spot], k: Int) -> [Int] {
        let n = Int(Double(board.count).squareRoot())
        guard n > 1, board.count == n * n else { return [] }
        var beds: [String: Int] = [:]
        var bed = [Int](repeating: -1, count: n * n)
        for (index, spot) in board.enumerated() where spot.bed != "pond" {
            let id = beds[spot.bed] ?? beds.count
            beds[spot.bed] = id
            bed[index] = id
        }
        let fixed = Set(board.indices.filter { board[$0].what.contains("hedgehog") })
        var columns = [Int](repeating: 0, count: n)
        var inBed = [Int](repeating: 0, count: max(n, beds.count))
        var placed: [Int] = []

        func fits(_ cell: Int) -> Bool {
            guard bed[cell] >= 0, columns[cell % n] < k, inBed[bed[cell]] < k else { return false }
            return !placed.contains { abs($0 / n - cell / n) <= 1 && abs($0 % n - cell % n) <= 1 }
        }
        func put(_ cell: Int) { placed.append(cell); columns[cell % n] += 1; inBed[bed[cell]] += 1 }
        func take(_ cell: Int) { placed.removeLast(); columns[cell % n] -= 1; inBed[bed[cell]] -= 1 }
        func search(_ row: Int, _ from: Int, _ count: Int) -> Bool {
            if count == k {
                let here = Set(placed.filter { $0 / n == row })
                guard fixed.filter({ $0 / n == row }).allSatisfy(here.contains) else { return false }
                return row == n - 1 ? true : search(row + 1, 0, 0)
            }
            for column in from..<n {
                let cell = row * n + column
                guard fits(cell) else { continue }
                put(cell)
                if search(row, column + 1, count + 1) { return true }
                take(cell)
            }
            return false
        }
        return search(0, 0, 0) ? placed.filter { !fixed.contains($0) } : []
    }

    /// Double taps the hedgehogs in, then reads the board and repairs what a slow simulator missed.
    func place(_ cells: [Int], on places: [CGPoint], every seconds: Double) {
        guard !places.isEmpty else { return }
        for cell in cells {
            doubleTouch(places[cell])
            pause(seconds)
        }
    }

    func solve(_ number: Int, every seconds: Double) {
        let level = Self.level(number)
        let places = spots(level.n)
        guard !places.isEmpty else { return host.note("PROBLEM level \(number): no board on the screen") }
        let cells = level.q.filter { !level.s.contains($0) }
        host.mark("level \(number) board \(level.n)x\(level.n), \(cells.count) hedgehogs to place")
        place(cells, on: places, every: seconds)
        repair(cells, places)
    }

    private func repair(_ cells: [Int], _ places: [CGPoint]) {
        for _ in 0..<3 {
            let board = read()
            guard board.count == places.count else { return }
            let missing = cells.filter { !board[$0].what.contains("hedgehog") }
            guard !missing.isEmpty else { return }
            host.mark("\(missing.count) double taps came through as single taps, again")
            place(missing, on: places, every: 0.9)
        }
    }

    /// Daily Garden and Quick Game. Returns false when no board opened.
    func solveScreen(every seconds: Double) -> Bool {
        guard text("Row 1, column 1,").waitForExistence(timeout: 90) else { return false }
        pause(1.5)
        let board = read()
        let n = Int(Double(board.count).squareRoot())
        let k = text("2 per row").exists ? 2 : 1
        let cells = answer(board, k: k)
        host.mark("board \(n)x\(n), \(k) per row, \(cells.count) hedgehogs to place")
        guard !cells.isEmpty else { return false }
        let places = spots(n)
        place(cells, on: places, every: seconds)
        repair(cells, places)
        return true
    }

    /// Double taps a free spot that is not part of the answer.
    func wrong(_ answer: [Int]) {
        let board = read()
        let n = Int(Double(board.count).squareRoot())
        guard n > 1, let cell = board.indices.first(where: { board[$0].what == "empty" && board[$0].bed != "pond" && !answer.contains($0) }) else {
            return host.mark("no free wrong spot found")
        }
        let places = spots(n)
        guard !places.isEmpty else { return }
        host.mark("wrong hedgehog on row \(cell / n + 1), column \(cell % n + 1)")
        doubleTouch(places[cell])
        pause(1.9)
    }

    // MARK: Windows that are not the game's

    /// Apple's tracking question or any other system alert. Always the answer that shares nothing.
    @discardableResult
    func answerAlert() -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.exists else { return answerConsentForm() }
        let title = alert.label
        for name in ["Ask App Not to Track", "Don’t Allow", "Don't Allow", "Not Now", "Cancel", "Close", "OK"] {
            let button = alert.buttons[name].firstMatch
            if button.exists {
                host.picture("system-alert-\(title.prefix(24).filter { $0.isLetter })")
                host.mark("system window \"\(title)\": \(name)")
                if let target = place(of: button) { touch(target) }
                pause(1)
                return true
            }
        }
        return false
    }

    /// Google's form for players in the EU. The recordings need ads, so a simulator says yes; `refusesConsent` says no.
    var refusesConsent = false
    private var formPictures = 0

    /// Is the left part of this button, beside its text, Google's blue on the real screen?
    private func isBlue(_ frame: CGRect) -> Bool {
        let screen = XCUIScreen.main.screenshot().image
        guard let image = screen.cgImage, frame.width > 60, screen.size.width > 0 else { return false }
        let scale = CGFloat(image.width) / screen.size.width
        let spot = CGRect(x: (frame.minX + 40) * scale, y: frame.midY * scale, width: 1, height: 1)
        guard let part = image.cropping(to: spot) else { return false }
        var color: [UInt8] = [0, 0, 0, 0]
        guard let context = CGContext(
            data: &color, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let red = Int(color[0]), green = Int(color[1]), blue = Int(color[2])
        return red < 70 && green > 70 && green < 140 && blue > 170
    }

    private func answerConsentForm() -> Bool {
        let name = refusesConsent ? "Do not consent" : "Consent"
        let choice = app.buttons[name].firstMatch
        // The SDK loads the form ahead: invisible, but XCTest already finds it and even calls it touchable.
        // So the picture of the screen decides: the button is blue.
        guard formPictures < 4, choice.exists, let first = try? choice.snapshot().frame, isBlue(first) else { return false }
        pause(1.5)
        guard let frame = try? choice.snapshot().frame, isBlue(frame) else { return false }
        formPictures += 1
        if formPictures == 1 { host.picture("state-consent-form") }
        host.mark("Google's consent form (EU): \(name)")
        touch(CGPoint(x: frame.midX, y: frame.midY))
        pause(2)
        return true
    }

    /// Leaves the win panel. The consent questions come here when they are due (R01-05): answers them until one of
    /// `next` is there.
    @discardableResult
    func leaveWin(_ label: String = "Next", to next: [String] = ["Pause", "Got it"], _ seconds: Double = 60) -> Bool {
        guard tap(label, then: 0.4) else { return false }
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if next.contains(where: { button($0).exists }), !button(label).exists { pause(1); return true }
            if !answerAlert() { pause(0.3) }
        }
        host.note("PROBLEM \"\(label)\" on the win panel did not lead to \(next.joined(separator: " or "))")
        host.picture("stuck-leaving-win")
        return false
    }

    /// True when the last `waitThroughAds` met a full-screen ad.
    private(set) var lastSawAd = false
    private var adPictures = 0

    /// Waits for one of `labels`. While something else covers the game (an ad), closes it with its own close button.
    @discardableResult
    func waitThroughAds(_ labels: [String], _ seconds: Double, adName: String) -> String? {
        let start = Date()
        var sawAd = false
        defer { lastSawAd = sawAd }
        while Date().timeIntervalSince(start) < seconds {
            for label in labels where button(label).exists {
                if sawAd { host.mark("ad closed") }
                return label
            }
            if answerAlert() { continue }
            let isGame = button("Pause").exists || text("Row 1, column 1,").exists
            if !isGame {
                if !sawAd {
                    sawAd = true
                    host.mark("full-screen ad on the screen (\(adName))")
                    pause(1.5)
                    adPictures += 1
                    host.picture(adName == "level 4" ? "30_ad_placeholder" : "ad-\(adName)")
                }
                closeAd()
            }
            pause(0.7)
        }
        host.note("PROBLEM waited \(Int(seconds)) s for \(labels.joined(separator: " or ")) (\(adName))")
        host.picture("stuck-\(adName)")
        return nil
    }

    /// After a tap that starts an ad: waits until `label` is covered or gone, then until one of `back` is there.
    /// Returns false when nothing happened (no ad came).
    @discardableResult
    func throughAd(leaving label: String, back: [String], adName: String) -> Bool {
        let end = Date().addingTimeInterval(25)
        while button(label).exists {
            if Date() > end {
                host.mark("\"\(label)\" is still on the screen, no ad came (\(adName))")
                return false
            }
            if !answerAlert() { pause(0.3) }
        }
        return waitThroughAds(back, 110, adName: adName) != nil
    }

    private func closeAd() {
        for name in ["Resume video", "Resume Video", "RESUME VIDEO", "Keep watching"] where button(name).exists {
            if let target = place(of: button(name)) { touch(target) }
            pause(4)
            return
        }
        // An ad can have several close buttons on top of each other, and only one of them works: try them in turn.
        let names = ["Close Advertisement", "Close", "close", "Close ad", "Close Ad", "Skip", "Skip ad", "Skip Ad", "Done"]
        // From one frozen copy of the screen: an ad may remove a button at any moment.
        var places: [CGPoint] = []
        func walk(_ node: XCUIElementSnapshot) {
            let frame: CGRect = node.frame
            if names.contains(node.label), frame.width > 0, frame.width < 200, frame.minX >= 0, frame.minY >= 0 {
                places.append(CGPoint(x: frame.midX, y: frame.midY))
            }
            for child in node.children { walk(child) }
        }
        if let tree = try? app.snapshot() { walk(tree) }
        places.append(CGPoint(x: 366, y: 71))
        places.append(CGPoint(x: 24, y: 71))
        touch(places[closeTries % places.count])
        closeTries += 1
        pause(1.2)
    }

    private var closeTries = 0

    /// After the last hedgehog: the celebration, maybe an ad, then the win panel.
    func waitForWin(_ name: String) -> Bool {
        let found = waitThroughAds(["Next", "Done"], 75, adName: name)
        if found != nil {
            host.mark("win panel (\(name))")
            pause(2.4)
        }
        return found != nil
    }
}
